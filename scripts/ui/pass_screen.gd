extends "res://scripts/ui/screen_base.gd"
## Goo Pass (free for everyone, earned only by playing): season header with days left, tier + XP bar,
## horizontal reward track of 40 tiers (Goo, tokens, chests, season-exclusive skin at 20 and hat at 40),
## claim one / CLAIM ALL with pop + confetti + flying coins, chests open right away, and how to earn Pass XP.

const ChestArt := preload("res://scripts/ui/chest_art.gd")
const ChestOverlay := preload("res://scripts/ui/chest_overlay.gd")
const ItemPreview := preload("res://scripts/ui/item_preview.gd")
const BarScript := preload("res://scripts/ui/candy_bar.gd")

const NODE_W := 168.0
const CARD_H := 226.0

## Test hooks
var claim_buttons := {}          # tier -> Button
var claim_all_button: Button
var track_scroll: ScrollContainer
var _info: Dictionary = {}
var _top: VBoxContainer
var _track_row: HBoxContainer
var _bottom: VBoxContainer
var _claim_row: Control


func _build() -> void:
	add_header("GOO PASS")
	_top = VBoxContainer.new()
	_top.add_theme_constant_override("separation", 14)
	column.add_child(_top)
	track_scroll = ScrollContainer.new()
	track_scroll.custom_minimum_size = Vector2(0, CARD_H + 190)
	track_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	track_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	track_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	column.add_child(track_scroll)
	var mc := MarginContainer.new()
	mc.add_theme_constant_override("margin_left", 6)
	mc.add_theme_constant_override("margin_right", 6)
	mc.mouse_filter = Control.MOUSE_FILTER_PASS
	track_scroll.add_child(mc)
	_track_row = HBoxContainer.new()
	_track_row.add_theme_constant_override("separation", 0)
	_track_row.mouse_filter = Control.MOUSE_FILTER_PASS
	mc.add_child(_track_row)
	_claim_row = HBoxContainer.new()
	(_claim_row as HBoxContainer).alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(_claim_row)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(sc)
	_bottom = VBoxContainer.new()
	_bottom.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bottom.add_theme_constant_override("separation", 12)
	sc.add_child(_bottom)
	_refresh(true)
	_show_rollover()


func _refresh(first: bool = false) -> void:
	_info = Progress.pass_info()
	var keep := track_scroll.scroll_horizontal
	for c in _top.get_children():
		c.queue_free()
	for c in _track_row.get_children():
		c.queue_free()
	for c in _claim_row.get_children():
		c.queue_free()
	for c in _bottom.get_children():
		c.queue_free()
	claim_buttons = {}
	claim_all_button = null
	_top.add_child(_season_card(first))
	var tier := int(_info.get("tier", 0))
	for t in range(1, GameData.PASS_TIERS + 1):
		_track_row.add_child(_tier_node(t, tier, first))
	var n := int(_info.get("claimable", 0))
	if n > 0:
		claim_all_button = UiKit.icon_text_button("gift", "CLAIM ALL (%d)" % n if n > 1 else "CLAIM REWARD", "accent", 34, Vector2(420, 96))
		claim_all_button.pressed.connect(_claim_all)
		_claim_row.add_child(claim_all_button)
		if first:
			UiKit.pop_in(claim_all_button, 0.3)
	else:
		var hint := UiKit.label("Swipe the track to see every reward", 24, Color.WHITE, 6, Color(UiKit.C_OUTLINE, 0.5))
		_claim_row.add_child(hint)
	_bottom.add_child(_earn_card())
	if first:
		UiKit.pop_in(_bottom.get_child(0), 0.25)
		# scroll so the next claimable (or current) tier is in view
		var focus := tier
		for t in range(1, tier + 1):
			if Progress.can_claim_pass_tier(t):
				focus = t
				break
		_scroll_to(maxi(focus, 1), false)
	else:
		track_scroll.set_deferred("scroll_horizontal", keep)


func _scroll_to(tier: int, animate: bool) -> void:
	var target := maxf((tier - 1) * NODE_W - 664.0 * 0.5 + NODE_W * 0.5, 0.0)
	if not animate:
		await get_tree().process_frame
		if is_instance_valid(track_scroll):
			track_scroll.scroll_horizontal = int(target)
		return
	var tw := create_tween()
	tw.tween_property(track_scroll, "scroll_horizontal", int(target), 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


# ================================================================================================ header

func _season_card(first: bool) -> Control:
	var sc: Color = _info.get("color", UiKit.C_PINK)
	var p := UiKit.panel(Color(1, 1, 1, 0.96), 40, 20)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 14)
	p.add_child(hb)
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 6)
	hb.add_child(vb)
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 8)
	vb.add_child(chips)
	chips.add_child(UiKit.chip("SEASON %d" % int(_info.get("number", 1)), sc, Color.WHITE, "ticket", 20))
	var dl := int(_info.get("days_left", 0))
	chips.add_child(UiKit.chip("%d day%s left" % [dl, "" if dl == 1 else "s"], Color(UiKit.C_OUTLINE, 0.5), Color.WHITE, "clock", 20))
	var nm := UiKit.label(str(_info.get("name", "")), 40, sc.darkened(0.3))
	nm.add_theme_font_override("font", UiKit.font(800))
	vb.add_child(nm)
	var tier := int(_info.get("tier", 0))
	var tl := UiKit.label("Tier %d / %d  ·  free for everyone" % [tier, GameData.PASS_TIERS], 23, UiKit.C_MUTED)
	vb.add_child(tl)
	var bar: Control = BarScript.new()
	bar.custom_minimum_size = Vector2(0, 36)
	bar.max_value = float(_info.get("tier_xp", GameData.PASS_TIER_XP))
	bar.value = float(_info.get("xp_in_tier", 0))
	bar.fill_color = sc
	if tier >= GameData.PASS_TIERS:
		bar.text_override = "PASS COMPLETE!"
	else:
		bar.text_override = "%d / %d XP" % [int(_info.get("xp_in_tier", 0)), int(_info.get("tier_xp", GameData.PASS_TIER_XP))]
	vb.add_child(bar)
	if first:
		bar.animate_in(0.2)
	# season exclusive hat preview
	var hat := str(_info.get("hat", ""))
	if GameData.has_item("hat", hat):
		var st := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = sc.lightened(0.78)
		sb.set_corner_radius_all(30)
		sb.anti_aliasing_size = 1.0
		st.add_theme_stylebox_override("panel", sb)
		st.mouse_filter = Control.MOUSE_FILTER_IGNORE
		st.clip_contents = true
		var box := Control.new()
		box.custom_minimum_size = Vector2(170, 180)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		st.add_child(box)
		var pv := ItemPreview.make("hat", hat, Vector2(170, 150))
		if pv is BlobPreview:
			(pv as BlobPreview).configure(str(_info.get("skin", Save.equipped("skin"))), Save.equipped("eyes"), "", "idle")
		box.add_child(pv)
		var cap := UiKit.label("TIER 40", 18, sc.darkened(0.35))
		cap.add_theme_font_override("font", UiKit.font(800))
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cap.position = Vector2(0, 148)
		cap.size = Vector2(170, 28)
		box.add_child(cap)
		hb.add_child(st)
	if first:
		UiKit.pop_in(p, 0.05)
	return p


# ================================================================================================ track

func _tier_node(t: int, tier: int, first: bool) -> Control:
	var r: Dictionary = Progress.pass_reward(t)
	var reached := t <= tier
	var claimed := (_info.get("claimed", []) as Array).has(t)
	var claimable := reached and not claimed
	var sc: Color = _info.get("color", UiKit.C_PINK)
	var special := r.has("item") or str(r.get("chest", "")) == "epic"
	var node := VBoxContainer.new()
	node.custom_minimum_size = Vector2(NODE_W, 0)
	node.add_theme_constant_override("separation", 8)
	node.mouse_filter = Control.MOUSE_FILTER_PASS
	# reward card
	var card := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("fff8e1") if special else Color(1, 1, 1, 0.96)
	if claimed:
		sb.bg_color = Color(0.93, 0.98, 0.96, 0.9)
	sb.set_corner_radius_all(30)
	sb.border_color = Color("ffc531") if claimable else (sc if special else Color(1, 1, 1, 0.0))
	sb.set_border_width_all(6 if claimable or special else 0)
	sb.shadow_color = Color(0.35, 0.1, 0.3, 0.18)
	sb.shadow_size = 8
	sb.shadow_offset = Vector2(0, 4)
	sb.anti_aliasing_size = 1.0
	sb.set_content_margin_all(6)
	card.add_theme_stylebox_override("panel", sb)
	card.custom_minimum_size = Vector2(NODE_W - 16, CARD_H)
	card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	node.add_child(card)
	var cv := VBoxContainer.new()
	cv.alignment = BoxContainer.ALIGNMENT_CENTER
	cv.add_theme_constant_override("separation", 4)
	cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(cv)
	cv.add_child(_reward_visual(r))
	var lab := UiKit.label(_short_label(r), 20, UiKit.C_TEXT)
	lab.add_theme_font_override("font", UiKit.font(800))
	lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lab.custom_minimum_size = Vector2(NODE_W - 30, 0)
	cv.add_child(lab)
	if not reached:
		card.modulate = Color(1, 1, 1, 0.72)
	# progress line + tier bubble
	var line := Control.new()
	line.custom_minimum_size = Vector2(NODE_W, 64)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.add_child(line)
	var left := ColorRect.new()
	left.color = sc if t <= tier else Color(1, 1, 1, 0.45)
	left.position = Vector2(0, 26)
	left.size = Vector2(NODE_W * 0.5, 12)
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(left)
	var right := ColorRect.new()
	right.color = sc if t + 1 <= tier else Color(1, 1, 1, 0.45)
	right.position = Vector2(NODE_W * 0.5, 26)
	right.size = Vector2(NODE_W * 0.5, 12)
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(right)
	if t == 1:
		left.visible = false
	if t == GameData.PASS_TIERS:
		right.visible = false
	var bub := PanelContainer.new()
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = sc if reached else Color("eadbe4")
	bsb.set_corner_radius_all(32)
	bsb.border_color = Color.WHITE
	bsb.set_border_width_all(4)
	bsb.anti_aliasing_size = 1.0
	bub.add_theme_stylebox_override("panel", bsb)
	bub.position = Vector2(NODE_W * 0.5 - 32, 0)
	bub.size = Vector2(64, 64)
	bub.custom_minimum_size = Vector2(64, 64)
	bub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(bub)
	var num := UiKit.label(str(t), 26, Color.WHITE if reached else UiKit.C_MUTED)
	num.add_theme_font_override("font", UiKit.font(800))
	num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	num.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bub.add_child(num)
	# state: claim button / claimed tick / locked
	var foot := CenterContainer.new()
	foot.custom_minimum_size = Vector2(NODE_W, 84)
	foot.mouse_filter = Control.MOUSE_FILTER_PASS
	node.add_child(foot)
	if claimable:
		var b := UiKit.button("CLAIM", "accent", 26, Vector2(140, 76))
		scroll_safe(b)
		b.pressed.connect(func() -> void:
			if was_drag(b):
				return
			_claim(t, card))
		foot.add_child(b)
		claim_buttons[t] = b
		if first:
			_pulse(card)
	elif claimed:
		foot.add_child(UiKit.chip("GOT IT", UiKit.C_MINT, Color.WHITE, "check", 20))
	else:
		var need := t * GameData.PASS_TIER_XP - int(_info.get("xp", 0))
		var lk := UiKit.chip("%d XP" % need if t == tier + 1 else "LOCKED", Color(UiKit.C_OUTLINE, 0.4), Color.WHITE, "lock", 18)
		foot.add_child(lk)
	return node


func _pulse(c: Control) -> void:
	c.pivot_offset = Vector2(NODE_W - 16, CARD_H) * 0.5
	var tw := c.create_tween().set_loops()
	tw.tween_property(c, "scale", Vector2(1.04, 1.04), 0.5).set_trans(Tween.TRANS_SINE)
	tw.tween_property(c, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_SINE)


func _short_label(r: Dictionary) -> String:
	if r.has("item"):
		var it: Dictionary = GameData.get_item(r["item"]["kind"], r["item"]["id"])
		return str(it.get("name", ""))
	if r.has("chest"):
		return str(GameData.CHESTS.get(r["chest"], GameData.CHESTS["common"])["name"])
	if int(r.get("tokens", 0)) > 0:
		return "%d Token%s" % [int(r["tokens"]), "s" if int(r["tokens"]) > 1 else ""]
	return "%s Goo" % UiKit.fmt(int(r.get("coins", 0)))


func _reward_visual(r: Dictionary) -> Control:
	var box := CenterContainer.new()
	box.custom_minimum_size = Vector2(NODE_W - 30, 140)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if r.has("item"):
		var kind := str(r["item"]["kind"])
		var pv := ItemPreview.make(kind, str(r["item"]["id"]), Vector2(140, 140))
		box.add_child(pv)
	elif r.has("chest"):
		var def: Dictionary = GameData.CHESTS.get(r["chest"], GameData.CHESTS["common"])
		var art := ChestArt.make(def["color"], 124, false)
		art.glow = 0.5 if r["chest"] == "epic" else 0.0
		box.add_child(art)
	else:
		var icon := GameData.reward_icon(r)
		var ic := UiIcon.make(icon, 96, Color.WHITE if icon == "coin" else UiKit.C_GRAPE)
		ic.shadow = icon != "coin"
		box.add_child(ic)
	return box


# ================================================================================================ claiming

func _claim(t: int, card: Control) -> void:
	var res: Dictionary = Progress.claim_pass_tier(t)
	if res.is_empty():
		Audio.play_sfx("error")
		return
	_celebrate([res], card.get_global_rect().get_center())


func _claim_all() -> void:
	var list: Array = Progress.claim_all_pass()
	if list.is_empty():
		return
	_celebrate(list, claim_all_button.get_global_rect().get_center() if claim_all_button else get_viewport().get_visible_rect().size * 0.5)


func _celebrate(list: Array, at: Vector2) -> void:
	Audio.play_sfx("reward")
	Audio.haptic("success")
	confetti_burst(at, 60 + 10 * mini(list.size(), 6))
	var coins := 0
	var tokens := 0
	var chests: Array = []
	var items: Array = []
	for res in list:
		coins += int(res.get("coins", 0))
		tokens += int(res.get("tokens", 0))
		chests.append_array(res.get("chests", []))
		if not (res.get("item", {}) as Dictionary).is_empty():
			items.append(res)
	if coins > 0:
		var pill: Control = header_node.get_node_or_null("Right")
		if pill:
			UiKit.fly_icons(self, "coin", at, pill.get_global_rect().get_center(), clampi(coins / 40, 3, 10))
		Audio.play_sfx("coin_fly")
	var bits: Array = []
	if coins > 0:
		bits.append("+%s Goo" % UiKit.fmt(coins))
	if tokens > 0:
		bits.append("+%d token%s" % [tokens, "s" if tokens > 1 else ""])
	if not bits.is_empty():
		Notify.toast("Pass reward: " + ", ".join(bits), _info.get("color", UiKit.C_PINK), "ticket")
	_refresh()
	# chests open right away, then season items are shown
	var opened: Array = []
	for t in chests:
		var r: Dictionary = Progress.open_chest(str(t))
		if not r.is_empty():
			opened.append(r)
	if not opened.is_empty():
		var ov := ChestOverlay.open(self, opened)
		if ov and not items.is_empty():
			ov.closed.connect(func() -> void: _show_items(items))
		elif ov:
			ov.closed.connect(func() -> void: _refresh())
	elif not items.is_empty():
		_show_items(items)


func _show_items(items: Array) -> void:
	if items.is_empty():
		_refresh()
		return
	var res: Dictionary = items[0]
	var rest := items.slice(1)
	var it: Dictionary = res["item"]
	var kind := str(it["kind"])
	var id := str(it["id"])
	Audio.play_sfx("item_unlock")
	var content := ItemPreview.make(kind, id, Vector2(320, 280), true)
	content.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var body := "Season exclusive %s: %s!" % [str(GameData.KIND_NAMES.get(kind, kind)).to_lower(), it["name"]]
	if not bool(res.get("item_new", true)):
		body = "You already had %s: +%s Goo instead." % [it["name"], UiKit.fmt(int(res.get("dupe_coins", 0)))]
	dialog("SEASON REWARD", body, [
		["EQUIP", "accent", func() -> void:
			Save.equip(kind, id)
			Audio.play_sfx("ui_toggle", 1.15)
			_show_items(rest)],
		["NICE", "primary", func() -> void: _show_items(rest)]], content, func() -> void: _show_items(rest))


# ================================================================================================ info

func _earn_card() -> Control:
	var p := UiKit.panel(Color(1, 1, 1, 0.9), 36, 22)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	p.add_child(vb)
	var h := UiKit.label("HOW TO EARN PASS XP", 26, UiKit.C_TEXT)
	h.add_theme_font_override("font", UiKit.font(800))
	vb.add_child(h)
	var x: Dictionary = GameData.PASS_XP
	var rows := [
		["play", "Play a run", "+%d (+ score bonus)" % int(x.get("run", 20))],
		["flag", "Complete a mission", "+%d" % int(x.get("mission", 25))],
		["calendar", "Daily challenge / login", "+%d / +%d" % [int(x.get("daily", 60)), int(x.get("login", 15))]],
		["trophy", "Weekly challenge", "+%d" % int(x.get("weekly", 150))],
	]
	if Progress.adventure_available():
		rows.append(["star", "Adventure star / boss", "+%d / +%d" % [int(x.get("star", 12)), int(x.get("boss", 80))]])
	for r in rows:
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 12)
		vb.add_child(hb)
		hb.add_child(UiIcon.make(r[0], 34, UiKit.C_GRAPE))
		var l := UiKit.label(r[1], 23, UiKit.C_TEXT)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.add_child(l)
		var v := UiKit.label(r[2], 23, UiKit.C_GRAPE)
		v.add_theme_font_override("font", UiKit.font(800))
		hb.add_child(v)
	var foot := UiKit.label("Unclaimed rewards are delivered automatically when a season ends.", 20, UiKit.C_MUTED)
	foot.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(foot)
	return p


func _show_rollover() -> void:
	var r: Dictionary = Progress.consume_pass_rollover()
	if r.is_empty():
		return
	var tiers := int(r.get("tiers", 0))
	dialog("NEW SEASON!", "Season %d is here! %s" % [int(_info.get("number", 1)),
		("Your %d unclaimed rewards from last season were delivered." % tiers) if tiers > 0 else "Fresh rewards to earn."],
		[["LET'S GO", "primary", Callable()]])
