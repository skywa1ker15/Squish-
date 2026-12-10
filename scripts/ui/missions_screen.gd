extends "res://scripts/ui/screen_base.gd"
## Missions (next score goal, 3 active missions with progress bars & rewards, one free reroll per day) +
## Weekly tab (3 challenges per Monday-based week, claim for Goo / Pass XP / tokens / chest) +
## Achievements tab (progress, rewards, cosmetic and title unlocks).

const TabBarScript := preload("res://scripts/ui/tab_bar.gd")
const BarScript := preload("res://scripts/ui/candy_bar.gd")

const ICON_COLORS := [Color("ff6fa8"), Color("5ab8ff"), Color("9b6bff")]

var tab_bar: PanelContainer
## Test hook: reroll buttons of the visible mission cards (index -> Button).
var reroll_buttons := {}
## Test hook: claim buttons of the visible weekly challenges (index -> Button).
var weekly_buttons := {}
var _list: VBoxContainer


func _build() -> void:
	add_header("MISSIONS")
	tab_bar = TabBarScript.new()
	tab_bar.active_style = "accent"
	var start: int = {"weekly": 1, "achievements": 2}.get(str(params.get("tab", "")), 0)
	tab_bar.setup([["MISSIONS", "flag"], ["WEEKLY", "calendar"], ["AWARDS", "trophy"]], start)
	tab_bar.tab_changed.connect(func(_i: int) -> void: _show())
	column.add_child(tab_bar)
	UiKit.pop_in(tab_bar, 0.08)
	_list = add_scroll(18)
	_show()
	Progress.mission_completed.connect(func(_m: Dictionary) -> void: _show())


func _clear() -> void:
	for c in _list.get_children():
		c.queue_free()


func _show() -> void:
	_clear()
	if tab_bar.current == 0:
		_show_missions()
	elif tab_bar.current == 1:
		_show_weekly()
	else:
		_show_achievements()


func _show_missions() -> void:
	reroll_buttons = {}
	var goal := _goal_card()
	_list.add_child(goal)
	UiKit.pop_in(goal, 0.03)
	var ms: Array = Progress.get_active_missions()
	var i := 0
	var can_reroll: bool = Progress.can_reroll_mission()
	for m in ms:
		var card := _mission_card(m, ICON_COLORS[i % ICON_COLORS.size()], i, can_reroll)
		_list.add_child(card)
		UiKit.pop_in(card, 0.08 + i * 0.07)
		i += 1
	var info := UiKit.panel(Color(1, 1, 1, 0.55), 36, 26)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 18)
	info.add_child(hb)
	var ic := UiIcon.make("info", 56, UiKit.C_GRAPE)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(ic)
	var tip := "Missions pay out Goo the moment you finish them. Completed missions are replaced after each run."
	tip += " Tap the dice to swap a mission (1 free swap per day)." if can_reroll else " Next free swap tomorrow."
	var l := UiKit.label(tip, 25, UiKit.C_TEXT)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(l)
	_list.add_child(info)
	UiKit.pop_in(info, 0.3)
	var st: Dictionary = Progress.get_stats()
	var done := UiKit.chip("%s missions completed" % UiKit.fmt(int(st.get("missions_completed", 0))), Color(UiKit.C_OUTLINE, 0.45), Color.WHITE, "check", 26)
	done.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_list.add_child(done)
	UiKit.pop_in(done, 0.36)


func _goal_card() -> Control:
	var goal: Dictionary = Progress.get_next_goal()
	var p := UiKit.panel(Color("fff8e1"), 40, 24)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 20)
	p.add_child(hb)
	hb.add_child(_icon_disc("trophy", Color("ffb31a"), 96))
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 8)
	hb.add_child(vb)
	var top := HBoxContainer.new()
	vb.add_child(top)
	var k := UiKit.label("NEXT GOAL", 20, Color("e39a12"))
	k.add_theme_font_override("font", UiKit.font(700))
	k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(k)
	top.add_child(UiKit.price_tag(int(goal["reward"]), 26, UiKit.C_TEXT))
	var d := UiKit.label("%s in one run" % goal["text"], 30, UiKit.C_TEXT)
	d.add_theme_font_override("font", UiKit.font(700))
	vb.add_child(d)
	var bar: Control = BarScript.new()
	bar.custom_minimum_size = Vector2(0, 34)
	bar.max_value = float(goal["score"])
	bar.value = float(Save.best_score)
	bar.fill_color = Color("ffc531")
	bar.text_override = "BEST %s" % UiKit.fmt(Save.best_score)
	vb.add_child(bar)
	bar.animate_in(0.2)
	return p


func _reroll(index: int) -> void:
	var m: Dictionary = Progress.reroll_mission(index)
	if m.is_empty():
		Audio.play_sfx("error")
		return
	Audio.play_sfx("whoosh", 1.2)
	Audio.haptic("light")
	Notify.toast("New mission: %s" % m["desc"], UiKit.C_MINT, "dice")
	_show()


func _mission_card(m: Dictionary, tint: Color, index: int = -1, can_reroll: bool = false) -> Control:
	var done := bool(m.get("done", false))
	var p := UiKit.panel(Color(1, 1, 1, 0.96), 40, 26)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 22)
	p.add_child(hb)
	hb.add_child(_icon_disc(str(m.get("icon", "target")), UiKit.C_MINT if done else tint, 104))
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 10)
	hb.add_child(vb)
	var kind_txt: String = {"run": "ONE RUN", "max": "ONE RUN", "total": "OVERALL"}.get(str(m.get("kind", "run")), "")
	var top := HBoxContainer.new()
	vb.add_child(top)
	var k := UiKit.label(kind_txt, 20, tint.darkened(0.1))
	k.add_theme_font_override("font", UiKit.font(700))
	k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(k)
	var rw := UiKit.price_tag(int(m.get("reward", 0)), 26, UiKit.C_TEXT)
	top.add_child(rw)
	if can_reroll and not done and index >= 0:
		var rb := UiKit.icon_button("dice", "secondary", 64)
		rb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		rb.pressed.connect(_reroll.bind(index))
		top.add_child(rb)
		reroll_buttons[index] = rb
	var d := UiKit.label(str(m.get("desc", "")), 30, UiKit.C_TEXT)
	d.add_theme_font_override("font", UiKit.font(700))
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.custom_minimum_size = Vector2(380, 0)
	vb.add_child(d)
	var bar: Control = BarScript.new()
	bar.custom_minimum_size = Vector2(0, 38)
	bar.max_value = float(m.get("target", 1))
	bar.value = float(m.get("progress", 0))
	bar.fill_color = UiKit.C_MINT if done else tint
	if done:
		bar.text_override = "COMPLETE!"
	vb.add_child(bar)
	bar.animate_in(0.25)
	return p


func _icon_disc(icon_name: String, col: Color, sz: float) -> Control:
	var pc := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(int(sz * 0.5))
	sb.border_color = col.darkened(0.18)
	sb.border_width_bottom = 7
	sb.set_content_margin_all(sz * 0.2)
	sb.content_margin_bottom = sz * 0.2 + 7
	sb.anti_aliasing_size = 1.2
	pc.add_theme_stylebox_override("panel", sb)
	pc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ic := UiIcon.make(icon_name, sz * 0.6, Color.WHITE)
	ic.shadow = true
	ic.shadow_color = Color(col.darkened(0.45), 0.45)
	pc.add_child(ic)
	return pc


func _show_weekly() -> void:
	weekly_buttons = {}
	var head := UiKit.panel(Color("eef6ff"), 40, 22)
	var hh := HBoxContainer.new()
	hh.add_theme_constant_override("separation", 18)
	head.add_child(hh)
	hh.add_child(_icon_disc("calendar", UiKit.C_SKY, 96))
	var hv := VBoxContainer.new()
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hv.add_theme_constant_override("separation", 4)
	hh.add_child(hv)
	var hl := UiKit.label("WEEKLY CHALLENGES", 30, UiKit.C_TEXT)
	hl.add_theme_font_override("font", UiKit.font(800))
	hv.add_child(hl)
	var secs: int = Progress.weekly_seconds_left()
	var left := ("%dd %dh" % [secs / 86400, (secs % 86400) / 3600]) if secs >= 86400 else ("%dh %02dm" % [secs / 3600, (secs % 3600) / 60])
	var sub := UiKit.label("New challenges in %s" % left, 23, UiKit.C_MUTED)
	hv.add_child(sub)
	_list.add_child(head)
	UiKit.pop_in(head, 0.03)
	var i := 0
	for w in Progress.get_weekly():
		var card := _weekly_card(w)
		_list.add_child(card)
		UiKit.pop_in(card, 0.08 + i * 0.07)
		i += 1
	var shield := "Streak shield: one missed day per week is forgiven for your daily streaks"
	shield += " (ready this week)." if Progress.streak_shield_ready("daily") else " (used this week)."
	var info := UiKit.panel(Color(1, 1, 1, 0.55), 36, 22)
	var ib := HBoxContainer.new()
	ib.add_theme_constant_override("separation", 16)
	info.add_child(ib)
	var ic := UiIcon.make("shield", 52, UiKit.C_SKY)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ib.add_child(ic)
	var l := UiKit.label(shield, 23, UiKit.C_TEXT)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ib.add_child(l)
	_list.add_child(info)
	UiKit.pop_in(info, 0.3)


func _weekly_card(w: Dictionary) -> Control:
	var done := bool(w["done"])
	var claimed := bool(w["claimed"])
	var tint: Color = Color("ff7a59") if bool(w.get("hard", false)) else UiKit.C_SKY
	var p := UiKit.panel(Color("f0fff9") if done and not claimed else Color(1, 1, 1, 0.96), 40, 22)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 18)
	p.add_child(hb)
	hb.add_child(_icon_disc("check" if claimed else str(w.get("icon", "star")), UiKit.C_MINT if done else tint, 96))
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 8)
	hb.add_child(vb)
	var k := UiKit.label("HARD" if bool(w.get("hard", false)) else "THIS WEEK", 20, tint.darkened(0.1))
	k.add_theme_font_override("font", UiKit.font(800))
	vb.add_child(k)
	var d := UiKit.label(str(w["desc"]), 28, UiKit.C_TEXT)
	d.add_theme_font_override("font", UiKit.font(700))
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(d)
	var rw := UiKit.chip(str(w["reward_text"]), Color("ffb020"), Color.WHITE, GameData.reward_icon(w["reward"]), 19)
	rw.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	vb.add_child(rw)
	var bar: Control = BarScript.new()
	bar.custom_minimum_size = Vector2(0, 34)
	bar.max_value = float(w["target"])
	bar.value = float(w["progress"])
	bar.fill_color = UiKit.C_MINT if done else tint
	if claimed:
		bar.text_override = "CLAIMED"
	vb.add_child(bar)
	bar.animate_in(0.2)
	if done and not claimed:
		var b := UiKit.button("CLAIM", "accent", 28, Vector2(140, 84))
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		scroll_safe(b)
		var idx := int(w["index"])
		b.pressed.connect(func() -> void:
			if was_drag(b):
				return
			_claim_weekly(idx, b))
		hb.add_child(b)
		weekly_buttons[idx] = b
	return p


func _claim_weekly(index: int, b: Control) -> void:
	var res: Dictionary = Progress.claim_weekly(index)
	if res.is_empty():
		Audio.play_sfx("error")
		return
	Audio.play_sfx("reward")
	Audio.haptic("success")
	confetti_burst(b.get_global_rect().get_center(), 60)
	Notify.toast("Weekly reward: %s" % GameData.reward_label(GameData.WEEKLY_REWARDS[mini(index, GameData.WEEKLY_REWARDS.size() - 1)]), UiKit.C_MINT, "trophy")
	var opened: Array = []
	for t in res.get("chests", []):
		var o: Dictionary = Progress.open_chest(str(t))
		if not o.is_empty():
			opened.append(o)
	_show()
	if not opened.is_empty():
		load("res://scripts/ui/chest_overlay.gd").open(self, opened)


func _show_achievements() -> void:
	var achs: Array = Progress.get_achievements()
	var got := 0
	for a in achs:
		if a["unlocked"]:
			got += 1
	var head := UiKit.panel(Color(1, 1, 1, 0.96), 40, 26)
	var hh := HBoxContainer.new()
	hh.add_theme_constant_override("separation", 20)
	head.add_child(hh)
	hh.add_child(_icon_disc("trophy", Color("ffb31a"), 104))
	var hv := VBoxContainer.new()
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hv.add_theme_constant_override("separation", 8)
	hh.add_child(hv)
	var hl := UiKit.label("%d / %d unlocked" % [got, achs.size()], 34, UiKit.C_TEXT)
	hl.add_theme_font_override("font", UiKit.font(700))
	hv.add_child(hl)
	var hb: Control = BarScript.new()
	hb.max_value = float(achs.size())
	hb.value = float(got)
	hb.fill_color = Color("ffb31a")
	hb.show_text = false
	hb.custom_minimum_size = Vector2(0, 30)
	hv.add_child(hb)
	hb.animate_in(0.2)
	_list.add_child(head)
	UiKit.pop_in(head, 0.05)
	# unlocked first, then by closeness to completion
	var sorted := achs.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["unlocked"] != b["unlocked"]:
			return not a["unlocked"]
		return float(a["progress"]) / maxf(float(a["target"]), 1.0) > float(b["progress"]) / maxf(float(b["target"]), 1.0))
	var i := 0
	for a in sorted:
		var row := _ach_row(a)
		_list.add_child(row)
		UiKit.pop_in(row, 0.08 + mini(i, 8) * 0.04)
		i += 1


func _ach_row(a: Dictionary) -> Control:
	var unlocked := bool(a["unlocked"])
	var p := UiKit.panel(Color(1, 1, 1, 0.96) if not unlocked else Color("fff8e1"), 36, 22)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 18)
	p.add_child(hb)
	hb.add_child(_icon_disc("trophy" if unlocked else "lock", Color("ffb31a") if unlocked else Color("cdb9c6"), 84))
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 6)
	hb.add_child(vb)
	var top := HBoxContainer.new()
	vb.add_child(top)
	var n := UiKit.label(str(a["name"]), 29, UiKit.C_TEXT)
	n.add_theme_font_override("font", UiKit.font(700))
	n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(n)
	top.add_child(UiKit.price_tag(int(a["reward"]), 24, UiKit.C_TEXT))
	var d := UiKit.label(str(a["desc"]), 23, UiKit.C_MUTED)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(d)
	for t in GameData.TITLES:
		if str(t[2]) == str(a.get("id", "")):
			var tc := UiKit.chip("Title: %s" % t[1], UiKit.C_GRAPE if unlocked else Color("cdb9c6"), Color.WHITE, "crown", 20)
			tc.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			vb.add_child(tc)
	var item: Dictionary = a.get("item", {})
	if not item.is_empty():
		var it: Dictionary = GameData.get_item(item["kind"], item["id"])
		var c := UiKit.chip("Unlocks %s %s" % [it.get("name", ""), GameData.KIND_NAMES.get(item["kind"], "").to_lower()],
			GameData.rarity_color(it.get("rarity", "rare")), Color.WHITE, "gift", 20)
		c.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		vb.add_child(c)
	if not unlocked:
		var bar: Control = BarScript.new()
		bar.custom_minimum_size = Vector2(0, 30)
		bar.font_size = 18
		bar.max_value = float(a["target"])
		bar.value = float(a["progress"])
		bar.fill_color = Color("ffb31a")
		vb.add_child(bar)
	return p
