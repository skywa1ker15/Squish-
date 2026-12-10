extends "res://scripts/ui/screen_base.gd"
## Shop (Goo only, never real money): CHESTS (free chest every 4 h, your chests, buyable chests with odds),
## BOOSTS (power-up upgrades 0..5, longer power-ups in runs) and DEALS (3 discounted cosmetics, new every day).
## params: {"tab": "chests" | "boosts" | "deals"}

const TabBarScript := preload("res://scripts/ui/tab_bar.gd")
const ChestArt := preload("res://scripts/ui/chest_art.gd")
const ChestOverlay := preload("res://scripts/ui/chest_overlay.gd")
const ItemPreview := preload("res://scripts/ui/item_preview.gd")

const TABS := ["chests", "boosts", "deals"]

var tab_bar: PanelContainer
## Test hooks: visible action buttons by key (free_chest, open_<type>, buy_<type>, upgrade_<id>, deal_<i>).
var buttons := {}
var _list: VBoxContainer
var _timer_labels: Array = []      # [[Label, Callable -> String]]
var _overlay: Control


func _build() -> void:
	add_header("SHOP")
	tab_bar = TabBarScript.new()
	tab_bar.active_style = "gold"
	var start := maxi(TABS.find(str(params.get("tab", "chests"))), 0)
	tab_bar.setup([["CHESTS", "chest"], ["BOOSTS", "bolt"], ["DEALS", "cart"]], start)
	tab_bar.tab_changed.connect(func(_i: int) -> void: _show())
	column.add_child(tab_bar)
	UiKit.pop_in(tab_bar, 0.08)
	_list = add_scroll(18)
	var t := Timer.new()
	t.wait_time = 1.0
	t.autostart = true
	t.timeout.connect(_tick)
	add_child(t)
	_show()


static func fmt_time(sec: int) -> String:
	sec = maxi(sec, 0)
	if sec >= 86400:
		return "%dd %dh" % [sec / 86400, (sec % 86400) / 3600]
	if sec >= 3600:
		return "%dh %02dm" % [sec / 3600, (sec % 3600) / 60]
	return "%dm %02ds" % [sec / 60, sec % 60]


func _tick() -> void:
	for e in _timer_labels:
		var l: Label = e[0]
		if is_instance_valid(l):
			l.text = (e[1] as Callable).call()
	# the free chest became ready while watching
	if tab_bar.current == 0 and buttons.has("free_chest_wait") and Progress.free_chests_ready() > 0:
		_show()


func _show() -> void:
	for c in _list.get_children():
		c.queue_free()
	buttons = {}
	_timer_labels = []
	match tab_bar.current:
		0:
			_show_chests()
		1:
			_show_boosts()
		_:
			_show_deals()


func _section(text: String, icon: String = "") -> Control:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	if icon != "":
		var ic := UiIcon.make(icon, 34, Color.WHITE)
		ic.shadow = true
		hb.add_child(ic)
	var l := UiKit.label(text, 30, Color.WHITE, 8, Color(UiKit.C_OUTLINE, 0.55))
	l.add_theme_font_override("font", UiKit.font(800))
	hb.add_child(l)
	return hb


func _note(text: String) -> Control:
	var info := UiKit.panel(Color(1, 1, 1, 0.55), 32, 22)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	info.add_child(hb)
	var ic := UiIcon.make("info", 48, UiKit.C_GRAPE)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(ic)
	var l := UiKit.label(text, 23, UiKit.C_TEXT)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(l)
	return info


func _bold(text: String, sz: int, col: Color = UiKit.C_TEXT) -> Label:
	var l := UiKit.label(text, sz, col)
	l.add_theme_font_override("font", UiKit.font(800))
	return l


func _price_button(amount: int, style: String = "gold", min_size: Vector2 = Vector2(200, 84)) -> Button:
	var b := UiKit.icon_text_button("coin", UiKit.fmt(amount), style, 32, min_size)
	scroll_safe(b)
	return b


# ================================================================================================ chests

func _show_chests() -> void:
	var cards: Array = []
	cards.append(_free_chest_card())
	var inv: Dictionary = Progress.chest_inventory()
	var have := 0
	for t in inv:
		have += int(inv[t])
	if have > 0:
		cards.append(_section("YOUR CHESTS", "gift"))
		cards.append(_inventory_card(inv))
	var star: Dictionary = Progress.next_star_chest() if Progress.has_method("next_star_chest") else {}
	cards.append(_section("BUY WITH GOO", "coin"))
	for t in GameData.CHEST_TYPES:
		cards.append(_buy_card(t))
	var tip := "Chests hold Goo, capsule tokens and cosmetics. Duplicates turn into Goo. Earn more chests from the Goo Pass, weekly challenges"
	if Progress.adventure_available() and int(star.get("stars", -1)) >= 0:
		tip += " and Adventure stars (%d / %d stars to the next one)." % [int(star["stars"]), int(star["next"])]
	else:
		tip += "."
	cards.append(_note(tip))
	for i in cards.size():
		_list.add_child(cards[i])
		UiKit.pop_in(cards[i], 0.03 + i * 0.05)


func _free_chest_card() -> Control:
	var ready: int = Progress.free_chests_ready()
	var p := UiKit.panel(Color("fffbe8") if ready > 0 else Color(1, 1, 1, 0.96), 40, 22)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 18)
	p.add_child(hb)
	var art := ChestArt.make(Color("ffb020"), 150, ready > 0)
	art.glow = 0.8 if ready > 0 else 0.0
	art.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(art)
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 6)
	hb.add_child(vb)
	vb.add_child(_bold("FREE CHEST", 34))
	var sub := UiKit.label("", 24, UiKit.C_MUTED)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(sub)
	var f := func() -> String:
		var r: int = Progress.free_chests_ready()
		if r >= GameData.FREE_CHEST_MAX:
			return "%d ready! Storage full." % r
		var left := "Next in %s" % fmt_time(Progress.free_chest_seconds_left())
		return ("%d ready!\n%s" % [r, left]) if r > 0 else left
	sub.text = f.call()
	_timer_labels.append([sub, f])
	var hint := UiKit.label("One every 4 hours, stores up to %d." % GameData.FREE_CHEST_MAX, 21, UiKit.C_MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(hint)
	if ready > 0:
		var b := UiKit.icon_text_button("gift", "OPEN", "accent", 32, Vector2(170, 92))
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		scroll_safe(b)
		b.pressed.connect(func() -> void:
			if was_drag(b):
				return
			_open_result(Progress.open_free_chest()))
		hb.add_child(b)
		buttons["free_chest"] = b
	else:
		var w := UiIcon.make("clock", 64, UiKit.C_MUTED)
		w.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hb.add_child(w)
		buttons["free_chest_wait"] = w
	return p


func _inventory_card(inv: Dictionary) -> Control:
	var p := UiKit.panel(Color(1, 1, 1, 0.96), 40, 20)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	p.add_child(vb)
	for t in GameData.CHEST_TYPES:
		var n := int(inv.get(t, 0))
		if n <= 0:
			continue
		var def: Dictionary = GameData.CHESTS[t]
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 16)
		vb.add_child(hb)
		var art := ChestArt.make(def["color"], 96, true)
		art.glow = 0.5
		hb.add_child(art)
		var nm := _bold("%s  x%d" % [def["name"], n], 30)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hb.add_child(nm)
		if n > 1:
			var all := UiKit.button("ALL", "secondary", 28, Vector2(110, 84))
			all.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			scroll_safe(all)
			all.pressed.connect(func() -> void:
				if was_drag(all):
					return
				var res: Array = []
				for i in int(Progress.chest_inventory().get(t, 0)):
					res.append(Progress.open_chest(t))
				_open_result(res))
			hb.add_child(all)
			buttons["open_all_" + t] = all
		var b := UiKit.button("OPEN", "accent", 30, Vector2(150, 84))
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		scroll_safe(b)
		b.pressed.connect(func() -> void:
			if was_drag(b):
				return
			_open_result(Progress.open_chest(t)))
		hb.add_child(b)
		buttons["open_" + t] = b
	return p


func _buy_card(t: String) -> Control:
	var def: Dictionary = GameData.CHESTS[t]
	var col: Color = def["color"]
	var p := UiKit.panel(Color(1, 1, 1, 0.96), 40, 20)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	p.add_child(hb)
	var art := ChestArt.make(col, 130, false)
	art.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(art)
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 6)
	hb.add_child(vb)
	vb.add_child(_bold(str(def["name"]), 30, col.darkened(0.35)))
	var cr: Array = def["coins"]
	var item_pct := int(round(float(def["item"]) * 100.0))
	var line := "%d–%d Goo  ·  %d%% item" % [int(cr[0]), int(cr[1]), item_pct]
	if float(def["token"]) >= 1.0:
		line += "  ·  token"
	elif float(def["token"]) > 0.0:
		line += "  ·  %d%% token" % int(round(float(def["token"]) * 100.0))
	var l := UiKit.label(line, 21, UiKit.C_MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(l)
	var odds := HFlowContainer.new()
	odds.add_theme_constant_override("h_separation", 6)
	odds.add_theme_constant_override("v_separation", 6)
	odds.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(odds)
	var o: Dictionary = def["odds"]
	for r in o:
		odds.add_child(UiKit.chip("%s %s%%" % [str(r).capitalize(), str(o[r]).trim_suffix(".0")], GameData.rarity_color(r), Color.WHITE, "", 17))
	var price := Progress.chest_price(t)
	var b := _price_button(price, "gold", Vector2(170, 84))
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if Save.coins < price:
		b.modulate = Color(1, 1, 1, 0.6)
	b.pressed.connect(func() -> void:
		if was_drag(b):
			return
		if Save.coins < price:
			_broke(b, price)
			return
		Audio.play_sfx("purchase")
		_open_result(Progress.buy_chest(t)))
	hb.add_child(b)
	buttons["buy_" + t] = b
	return p


func _broke(b: Control, price: int) -> void:
	Audio.play_sfx("error")
	Audio.haptic("fail")
	UiKit.shake(b, 12.0)
	Notify.toast("You need %s more Goo" % UiKit.fmt(price - Save.coins), UiKit.C_CORAL, "coin")


func _open_result(res) -> void:
	if (res is Dictionary and (res as Dictionary).is_empty()) or (res is Array and (res as Array).is_empty()):
		Audio.play_sfx("error")
		return
	_overlay = ChestOverlay.open(self, res)
	if _overlay:
		_overlay.closed.connect(_show)


# ================================================================================================ boosts

func _show_boosts() -> void:
	var cards: Array = []
	cards.append(_note("Power-ups pop up during runs. Upgrades make them last longer (+15% per level) and give the shield extra hits. Paid with Goo you earn by playing."))
	for p in GameData.POWERUPS:
		cards.append(_boost_card(str(p[0])))
	for i in cards.size():
		_list.add_child(cards[i])
		UiKit.pop_in(cards[i], 0.03 + i * 0.05)


func _boost_card(id: String) -> Control:
	var info: Dictionary = GameData.powerup_info(id)
	var col: Color = info["color"]
	var lvl: int = Progress.powerup_level(id)
	var cost: int = Progress.powerup_upgrade_cost(id)
	var p := UiKit.panel(Color(1, 1, 1, 0.96), 40, 20)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	p.add_child(hb)
	hb.add_child(_icon_disc(str(info["icon"]), col, 96))
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 6)
	hb.add_child(vb)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	vb.add_child(top)
	top.add_child(_bold(str(info["name"]), 30))
	var pips := HBoxContainer.new()
	pips.add_theme_constant_override("separation", 5)
	pips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for i in GameData.POWERUP_MAX:
		var d := Panel.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = col if i < lvl else Color("eadbe4")
		sb.set_corner_radius_all(8)
		sb.anti_aliasing_size = 1.0
		d.add_theme_stylebox_override("panel", sb)
		d.custom_minimum_size = Vector2(18, 18)
		d.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pips.add_child(d)
	top.add_child(pips)
	var desc := UiKit.label(str(info["desc"]), 22, UiKit.C_MUTED)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(desc)
	var eff := GameData.powerup_effect_text(id, float(info["base"]), lvl)
	if cost >= 0:
		eff += "  →  " + GameData.powerup_effect_text(id, float(info["base"]), lvl + 1)
	var el := _bold(eff, 22, col.darkened(0.3))
	vb.add_child(el)
	if cost < 0:
		var mx := UiKit.chip("MAX", UiKit.C_MINT, Color.WHITE, "check", 26)
		mx.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hb.add_child(mx)
	else:
		var b := _price_button(cost, "gold", Vector2(170, 84))
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if Save.coins < cost:
			b.modulate = Color(1, 1, 1, 0.6)
		b.pressed.connect(func() -> void:
			if was_drag(b):
				return
			if not Progress.upgrade_powerup(id):
				_broke(b, cost)
				return
			Audio.play_sfx("purchase")
			Audio.play_sfx("level_up", 1.3)
			Audio.haptic("success")
			confetti_burst(b.get_global_rect().get_center(), 40)
			Notify.toast("%s upgraded to level %d!" % [info["name"], Progress.powerup_level(id)], col, str(info["icon"]))
			_show())
		hb.add_child(b)
		buttons["upgrade_" + id] = b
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


# ================================================================================================ deals

func _show_deals() -> void:
	var cards: Array = []
	var head := HBoxContainer.new()
	head.add_child(_section("TODAY'S DEALS", "cart"))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	var f := func() -> String: return "New in " + fmt_time(Progress.seconds_to_midnight())
	var tl := UiKit.chip(f.call(), Color(UiKit.C_OUTLINE, 0.45), Color.WHITE, "clock", 22)
	head.add_child(tl)
	_timer_labels.append([tl.find_children("*", "Label", true, false)[0], f])
	cards.append(head)
	var deals: Array = Progress.get_deals()
	if deals.is_empty():
		cards.append(_note("You own every cosmetic that can be on sale. Amazing!"))
	for i in deals.size():
		cards.append(_deal_card(deals[i], i))
	cards.append(_note("Three cosmetics on sale every day, at least one hat. Bought with Goo only."))
	for i in cards.size():
		_list.add_child(cards[i])
		UiKit.pop_in(cards[i], 0.03 + i * 0.05)


func _deal_card(d: Dictionary, i: int) -> Control:
	var kind := str(d["kind"])
	var id := str(d["id"])
	var it: Dictionary = GameData.get_item(kind, id)
	var rc := GameData.rarity_color(str(it["rarity"]))
	var owned := bool(d["owned"])
	var p := UiKit.panel(Color(1, 1, 1, 0.96), 40, 18)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	p.add_child(hb)
	var stage := PanelContainer.new()
	var ssb := StyleBoxFlat.new()
	ssb.bg_color = rc.lightened(0.82)
	ssb.set_corner_radius_all(30)
	ssb.anti_aliasing_size = 1.0
	stage.add_theme_stylebox_override("panel", ssb)
	stage.clip_contents = true
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(ItemPreview.make(kind, id, Vector2(180, 170)))
	hb.add_child(stage)
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 8)
	hb.add_child(vb)
	var tags := HBoxContainer.new()
	tags.add_theme_constant_override("separation", 6)
	vb.add_child(tags)
	tags.add_child(UiKit.chip(str(GameData.KIND_NAMES.get(kind, kind)).to_upper(), rc, Color.WHITE, "", 18))
	if not owned:
		tags.add_child(UiKit.chip("-%d%%" % int(d["off"]), UiKit.C_CORAL, Color.WHITE, "", 18))
	var nm := _bold(str(it["name"]), 30)
	nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(nm)
	if owned:
		var oc := UiKit.chip("OWNED", UiKit.C_MINT, Color.WHITE, "check", 24)
		oc.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		vb.add_child(oc)
		return p
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	vb.add_child(row)
	var was := UiKit.label(UiKit.fmt(int(d["was"])), 22, UiKit.C_MUTED)
	was.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var strike := ColorRect.new()
	strike.color = Color(UiKit.C_CORAL, 0.85)
	strike.mouse_filter = Control.MOUSE_FILTER_IGNORE
	was.add_child(strike)
	was.resized.connect(func() -> void:
		strike.position = Vector2(-2, was.size.y * 0.5 - 1.5)
		strike.size = Vector2(was.size.x + 4, 3))
	row.add_child(was)
	var price := int(d["price"])
	var b := _price_button(price, "gold", Vector2(170, 80))
	if Save.coins < price:
		b.modulate = Color(1, 1, 1, 0.6)
	b.pressed.connect(func() -> void:
		if was_drag(b):
			return
		if not Progress.buy_deal(i):
			_broke(b, price)
			return
		Audio.play_sfx("purchase")
		Audio.haptic("success")
		confetti_burst(b.get_global_rect().get_center(), 50)
		_deal_bought(kind, id))
	row.add_child(b)
	buttons["deal_%d" % i] = b
	return p


func _deal_bought(kind: String, id: String) -> void:
	var it: Dictionary = GameData.get_item(kind, id)
	var content := ItemPreview.make(kind, id, Vector2(300, 260), true)
	content.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	dialog("YOURS!", "%s is now in your collection." % it["name"], [
		["EQUIP", "accent", func() -> void:
			Save.equip(kind, id)
			Audio.play_sfx("ui_toggle", 1.15)
			_show()],
		["NICE", "primary", _show]], content, _show)
