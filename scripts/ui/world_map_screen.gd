extends "res://scripts/ui/screen_base.gd"
## Adventure world map (owner: adventure agent). Router.goto("world_map", {"focus": "w1_3"}).
## A vertical, scrolling candy-board: World 1 at the bottom, World 6 at the top. Each world is its own section
## (themed gradient backdrop + landmarks, a banner, a winding dashed path through 9 level nodes and the boss
## node, and a star gate below it while locked). The player's blob token sits on the selected node and hops
## along the path to a newly chosen one; the level card at the bottom shows objectives / earned stars / best
## score and the PLAY button. Every section is drawn once through the batching Pen (shapes, then text) and only
## repainted when the selection changes; off-screen sections are culled by the canvas.

const AD := preload("res://scripts/adventure/adventure_data.gd")
const Art := preload("res://scripts/game/game_art.gd")
const Pen := preload("res://scripts/game/hud_pen.gd")

const SEC_H := 1340.0
const NODE_STEP := 94.0
const NODE_R := 36.0
const BOSS_R := 52.0
const TOP_PAD := 60.0

var scroll: ScrollContainer
var canvas: Control
var sections: Array = []          ## Control per world (index 0 = world 1)
var token: BlobPreview
var card: PanelContainer
var card_box: VBoxContainer
var play_btn: Button
var stars_chip: PanelContainer
var selected := ""
var _token_level := ""
var _hop_queue: Array = []
var _hop_t := -1.0
var _hop_from := Vector2.ZERO
var _hop_to := Vector2.ZERO
var _pulse := Control.new()
var _t := 0.0
var _width := 656.0


func _build() -> void:
	add_header("ADVENTURE", true)
	var info := HBoxContainer.new()
	info.add_theme_constant_override("separation", 12)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(info)
	stars_chip = UiKit.chip("%d/%d" % [AD.total_stars(), AD.max_stars()], Color("ffb31a"), Color.WHITE, "star", 26)
	info.add_child(stars_chip)
	var nxt_w := AD.highest_unlocked_world() + 1
	var hint := "All worlds open!" if nxt_w > AD.WORLD_COUNT else "%s opens at %d stars" % [str(AD.world(nxt_w).name), AD.gate_stars(nxt_w)]
	var hl := UiKit.label(hint, 24, UiKit.C_MUTED)
	hl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hl.clip_text = true
	info.add_child(hl)
	scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	column.add_child(scroll)
	canvas = Control.new()
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas.custom_minimum_size = Vector2(0, TOP_PAD + SEC_H * AD.WORLD_COUNT + 40.0)
	canvas.mouse_filter = Control.MOUSE_FILTER_PASS
	scroll.add_child(canvas)
	for w in range(1, AD.WORLD_COUNT + 1):
		var s := MapSection.new()
		s.screen = self
		s.world = w
		s.mouse_filter = Control.MOUSE_FILTER_PASS
		canvas.add_child(s)
		sections.append(s)
	_pulse.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pulse.draw.connect(_draw_pulse)
	canvas.add_child(_pulse)
	token = BlobPreview.new()
	token.interactive = false
	token.can_sleep = false
	token.blob_scale = 0.9
	token.mouse_filter = Control.MOUSE_FILTER_IGNORE
	token.size = Vector2(96, 96)
	canvas.add_child(token)
	token.configure(Save.equipped("skin"), Save.equipped("eyes"), "", "idle")
	canvas.resized.connect(_layout_sections)
	_build_card()
	var focus := str(params.get("focus", ""))
	if not AD.has_level(focus):
		focus = AD.current_level_id()
	selected = focus
	_token_level = focus
	_refresh_card()
	_layout_sections.call_deferred()
	_scroll_to.call_deferred(selected, false)
	_celebrate_unlocks.call_deferred()
	if ResourceLoader.exists("res://assets/audio/music/map.ogg"):
		Audio.call_deferred("play_music", "map")


func _process(delta: float) -> void:
	_t += delta
	if _hop_t >= 0.0:
		_hop_t += delta / 0.26
		var k := clampf(_hop_t, 0.0, 1.0)
		var p := _hop_from.lerp(_hop_to, k) + Vector2(0, -70.0 * sin(k * PI))
		token.position = p - token.size * Vector2(0.5, 0.86)
		if _hop_t >= 1.0:
			_hop_t = -1.0
			token.jiggle(0.7)
			if not _hop_queue.is_empty():
				_hop_next()
	_pulse.queue_redraw()


# ============================================================================================ geometry

func section_top(w: int) -> float:
	return TOP_PAD + SEC_H * float(AD.WORLD_COUNT - w)


## Node centre (canvas coords) of level idx (1..10) in world w.
func node_pos(w: int, idx: int) -> Vector2:
	var y := section_top(w) + SEC_H - 290.0 - NODE_STEP * float(idx - 1)
	if idx == AD.LEVELS_PER_WORLD:
		y -= 60.0
	var xf := 0.5 + 0.3 * sin(float(idx - 1) * 0.82 + float(w) * 1.7)
	if idx == AD.LEVELS_PER_WORLD:
		xf = 0.5
	return Vector2(_width * xf, y)


func level_pos(id: String) -> Vector2:
	var lv := AD.level(id)
	return node_pos(int(lv.world), int(lv.index))


func _layout_sections() -> void:
	_width = maxf(canvas.size.x, 300.0)
	for i in sections.size():
		var s: Control = sections[i]
		s.position = Vector2(0, section_top(i + 1))
		s.size = Vector2(_width, SEC_H)
		s.queue_redraw()
	_pulse.position = Vector2.ZERO
	_pulse.size = canvas.size
	if _hop_t < 0.0:
		_place_token(_token_level)


func _place_token(id: String) -> void:
	token.position = level_pos(id) - token.size * Vector2(0.5, 0.86)


func _scroll_to(id: String, smooth: bool) -> void:
	var y := level_pos(id).y - scroll.size.y * 0.55
	y = clampf(y, 0.0, maxf(0.0, canvas.custom_minimum_size.y - scroll.size.y))
	if smooth:
		create_tween().tween_property(scroll, "scroll_vertical", int(y), 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	else:
		scroll.scroll_vertical = int(y)


# ============================================================================================ interaction

func on_node_tapped(id: String) -> void:
	if not AD.is_level_unlocked(id):
		Audio.play_sfx("error" if Audio.has_sfx("error") else "ui_back")
		var lv := AD.level(id)
		var w := int(lv.world)
		if not AD.is_world_unlocked(w):
			Notify.toast("Collect %d stars or beat %s to open %s" % [AD.gate_stars(w), str(AD.world(w - 1).boss), str(AD.world(w).name)], Color("ffb31a"), "star")
		else:
			Notify.toast("Clear %s first!" % AD.short_label(AD.level_id(w, int(lv.index) - 1)), Color("9a7f93"), "lock")
		UiKit.shake(card)
		return
	if id == selected:
		_play()
		return
	selected = id
	_refresh_card()
	_start_hops(id)
	for s in sections:
		(s as Control).queue_redraw()
	UiKit.pop_in(card, 0.0)


func _start_hops(id: String) -> void:
	_hop_queue.clear()
	var a := AD.level(_token_level)
	var b := AD.level(id)
	var ia := (int(a.world) - 1) * AD.LEVELS_PER_WORLD + int(a.index)
	var ib := (int(b.world) - 1) * AD.LEVELS_PER_WORLD + int(b.index)
	var step := 1 if ib > ia else -1
	var n := absi(ib - ia)
	if n <= 5:
		var i := ia
		while i != ib:
			i += step
			_hop_queue.append(AD.level_id((i - 1) / AD.LEVELS_PER_WORLD + 1, (i - 1) % AD.LEVELS_PER_WORLD + 1))
	else:
		_hop_queue.append(id)
	if _hop_t < 0.0:
		_hop_next()


func _hop_next() -> void:
	var nxt: String = _hop_queue.pop_front()
	_hop_from = level_pos(_token_level)
	_hop_to = level_pos(nxt)
	_token_level = nxt
	_hop_t = 0.0
	var sid := "map_step"
	Audio.play_sfx(sid if Audio.has_sfx(sid) else "ui_toggle", 1.0 + 0.06 * float(_hop_queue.size()), -3.0)


func _play() -> void:
	if not AD.is_level_unlocked(selected):
		return
	Audio.play_sfx("ui_click")
	Router.goto("game", {"mode": "adventure", "level_id": selected})


func on_back() -> bool:
	Router.goto("menu")
	return true


func _celebrate_unlocks() -> void:
	var p := AD.progress()
	var seen: Dictionary = p.seen_unlocks
	for w in range(2, AD.WORLD_COUNT + 1):
		if AD.is_world_unlocked(w) and not seen.has(str(w)):
			seen[str(w)] = true
			Save.mark_dirty()
			Audio.play_sfx("unlock" if Audio.has_sfx("unlock") else "reward")
			Notify.toast("%s unlocked!" % str(AD.world(w).name), AD.world(w).color, "star")
			var gp := canvas.global_position + Vector2(_width * 0.5, section_top(w) + SEC_H - 120.0)
			confetti_burst(gp - global_position, 60)


# ============================================================================================ level card

func _build_card() -> void:
	card = UiKit.panel(Color(1, 1, 1, 0.96), 40, 24)
	column.add_child(card)
	card_box = VBoxContainer.new()
	card_box.add_theme_constant_override("separation", 10)
	card.add_child(card_box)


func _refresh_card() -> void:
	for c in card_box.get_children():
		c.queue_free()
	var lv := AD.level(selected)
	var w := int(lv.world)
	var wd := AD.world(w)
	var unlocked := AD.is_level_unlocked(selected)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	card_box.add_child(top)
	var badge := UiKit.chip(AD.short_label(selected), wd.color, Color.WHITE, "skull" if bool(lv.boss) else "", 28)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(badge)
	var name_col := VBoxContainer.new()
	name_col.add_theme_constant_override("separation", -4)
	name_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(name_col)
	var nl := UiKit.label(str(lv.name), 36, UiKit.C_TEXT)
	nl.add_theme_font_override("font", UiKit.font(700))
	name_col.add_child(nl)
	var sub := str(lv.get("boss_tag", "")) if bool(lv.boss) else str(wd.name)
	name_col.add_child(UiKit.label(sub, 22, UiKit.C_MUTED))
	var best := AD.best_of(selected)
	if best > 0:
		var bl := UiKit.chip("BEST " + UiKit.fmt(best), Color("fff0c2"), Color("b36b00"), "trophy", 22)
		bl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		top.add_child(bl)
	var mask := AD.mask_of(selected)
	var objs: Array = lv.objectives
	for i in objs.size():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		card_box.add_child(row)
		var got := (mask & (1 << i)) != 0
		row.add_child(UiIcon.make("star", 34, Color("ffc93c") if got else Color(0.82, 0.76, 0.8)))
		var ol := UiKit.label(str(objs[i].text), 26, UiKit.C_TEXT if got else UiKit.C_MUTED)
		ol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(ol)
		if got:
			row.add_child(UiIcon.make("check", 30, UiKit.C_MINT))
	if not unlocked:
		var why := ""
		if not AD.is_world_unlocked(w):
			why = "Collect %d stars or beat %s" % [AD.gate_stars(w), str(AD.world(w - 1).boss)]
		else:
			why = "Clear %s to unlock" % AD.short_label(AD.level_id(w, int(lv.index) - 1))
		play_btn = UiKit.icon_text_button("lock", why, "ghost", 26, Vector2(0, 84))
		play_btn.disabled = true
	else:
		play_btn = UiKit.icon_text_button("play", "FIGHT!" if bool(lv.boss) else "PLAY", "primary", 42, Vector2(0, 96))
		play_btn.pressed.connect(_play)
	card_box.add_child(play_btn)
	if stars_chip != null:
		var l: Label = stars_chip.get_meta("label")
		l.text = "%d/%d" % [AD.total_stars(), AD.max_stars()]


# ============================================================================================ pulse overlay

func _draw_pulse() -> void:
	var p := level_pos(selected)
	var lv := AD.level(selected)
	var r := BOSS_R if bool(lv.boss) else NODE_R
	var k := fposmod(_t * 0.9, 1.0)
	var col: Color = AD.world(int(lv.world)).color
	_pulse.draw_arc(p, r + 8.0 + 26.0 * k, 0.0, TAU, 40, Color(Color.WHITE, 0.8 * (1.0 - k)), 5.0, true)
	_pulse.draw_arc(p, r + 6.0, 0.0, TAU, 40, Color(col.lightened(0.4), 0.9), 4.0, true)


# ============================================================================================ section painter

class MapSection extends Control:
	var screen: Node = null
	var world := 1
	var pen: RefCounted = Pen.new()
	var _down := Vector2.INF

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			var mb := e as InputEventMouseButton
			if mb.pressed:
				_down = mb.position
			elif _down != Vector2.INF:
				if mb.position.distance_to(_down) < 24.0:
					_tap(mb.position)
				_down = Vector2.INF

	func _tap(lp: Vector2) -> void:
		var best := ""
		var bd := 70.0
		for i in range(1, AD.LEVELS_PER_WORLD + 1):
			var np: Vector2 = screen.node_pos(world, i) - position
			var d := np.distance_to(lp)
			if d < bd:
				bd = d
				best = AD.level_id(world, i)
		if best != "":
			screen.on_node_tapped(best)

	func _draw() -> void:
		var texts: Array = []
		pen.begin(self)
		_paint(pen, texts)
		pen.end()
		pen.begin(self)
		for t in texts:
			if t.size() > 6:
				Art.title(pen, t[0], t[1], t[2], t[3])
			else:
				Art.text(pen, t[0], t[1], t[2], t[3], t[4], t[5], 700)
		pen.end()

	func _paint(p: Object, texts: Array) -> void:
		var wd: Dictionary = AD.world(world)
		var st := ThemeStyles.get_style(str(wd.theme))
		var w := size.x
		var h := size.y
		var open := AD.is_world_unlocked(world)
		var top_c: Color = st.get("bg_top", Color("ffd0e6"))
		var bot_c: Color = st.get("bg_bottom", Color("ffe8f3"))
		var acc: Color = wd.color
		# backdrop band (blends into the neighbours at the seams)
		var band := PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, h), Vector2(0, h)])
		Art.vgrad_poly(p, band, top_c, bot_c)
		_landmarks(p, w, h, acc, Color(wd.color2))
		if not open:
			p.draw_colored_polygon(band, Color(0.12, 0.06, 0.14, 0.42))
		# path through the nodes
		var pts := PackedVector2Array()
		var entry := Vector2(w * 0.5, h - 150.0)
		pts.append(entry)
		for i in range(1, AD.LEVELS_PER_WORLD + 1):
			pts.append(screen.node_pos(world, i) - position)
		pts.append(Vector2(w * 0.5, -30.0))
		var smooth := _smooth(pts, 8)
		var cleared_upto := 0
		for i in range(1, AD.LEVELS_PER_WORLD + 1):
			if AD.is_cleared(AD.level_id(world, i)):
				cleared_upto = i
		p.draw_polyline(smooth, Color(0.25, 0.08, 0.22, 0.25), 22.0, true)
		_dashed(p, smooth, Color(1, 1, 1, 0.9 if open else 0.45), 12.0, 22.0, 16.0)
		if cleared_upto > 0:
			var n := mini(smooth.size(), cleared_upto * 8 + 1)
			_dashed(p, smooth.slice(0, n), Color("ffc93c"), 12.0, 22.0, 16.0)
		# nodes
		for i in range(1, AD.LEVELS_PER_WORLD + 1):
			_node(p, texts, i, acc)
		# world banner (bottom of the section, where the path enters)
		var br := Rect2(Vector2(40, h - 150.0), Vector2(w - 80, 104))
		Art.glossy_rrect(p, br, 52.0, acc if open else Color(0.6, 0.55, 0.6), (acc if open else Color(0.4, 0.35, 0.4)).darkened(0.45), 1.2, 1.0)
		Art.glossy_disc(p, br.position + Vector2(56, 52), 36.0, Color.WHITE, 0.0)
		texts.append([br.position + Vector2(56, 52), str(world), 40, acc.darkened(0.3), 0, Color.BLACK])
		texts.append([Vector2(br.get_center().x + 26, br.position.y + 38), str(wd.name).to_upper(), 40, acc, 0, 0, 0])
		var ws := AD.world_stars(world)
		var sub := "%d / 30" % ws
		texts.append([Vector2(br.get_center().x + 40, br.position.y + 80), sub, 24, Color(1, 1, 1, 0.95), 0, Color.BLACK])
		p.draw_colored_polygon(Art.star_pts(Vector2(br.get_center().x + 40 - Art.text_width(sub, 24) * 0.5 - 20, br.position.y + 80), 13.0, 6.0), Color("ffe27a"))
		# star gate below the banner (worlds 2..6)
		if world > 1:
			var gy := h - 26.0
			var gc := Color("ffc93c") if open else Color(0.4, 0.3, 0.42)
			p.draw_line(Vector2(30, gy), Vector2(w - 30, gy), Color(gc.darkened(0.3), 0.9), 10.0, true)
			for k in 9:
				var x := 30.0 + (w - 60.0) * float(k) / 8.0
				Art.glossy_disc(p, Vector2(x, gy), 11.0, gc, 0.0)
			var pill := Rect2(Vector2(w * 0.5 - 118, gy - 30), Vector2(236, 60))
			Art.glossy_rrect(p, pill, 30.0, Color("fff7fb"), gc.darkened(0.35), 1.0, 1.0)
			p.draw_colored_polygon(Art.star_pts(pill.position + Vector2(36, 30), 17.0, 8.0), Color("ffc93c"))
			var gt := "OPEN" if open else "%d / %d" % [mini(AD.total_stars(), AD.gate_stars(world)), AD.gate_stars(world)]
			texts.append([pill.get_center() + Vector2(14, 0), gt, 28, UiKit.C_TEXT, 0, Color.BLACK])
			if not open:
				_lock(p, pill.end + Vector2(-34, -30), 13.0, UiKit.C_TEXT)

	func _node(p: Object, texts: Array, i: int, acc: Color) -> void:
		var id := AD.level_id(world, i)
		var c: Vector2 = screen.node_pos(world, i) - position
		var boss := i == AD.LEVELS_PER_WORLD
		var r := BOSS_R if boss else NODE_R
		var unlocked := AD.is_level_unlocked(id)
		var stars := AD.stars_of(id)
		var col := acc if unlocked else Color(0.7, 0.66, 0.7)
		if boss and unlocked:
			col = acc.darkened(0.15)
		p.draw_circle(c + Vector2(0, 7), r, Color(0.2, 0.05, 0.18, 0.28))
		Art.glossy_disc(p, c, r + 6.0, Color.WHITE, 0.0)
		Art.glossy_disc(p, c, r, col, 0.0)
		if boss:
			# crown spikes
			var cr := PackedVector2Array([c + Vector2(-34, -r + 6), c + Vector2(-38, -r - 22), c + Vector2(-16, -r - 6),
				c + Vector2(0, -r - 30), c + Vector2(16, -r - 6), c + Vector2(38, -r - 22), c + Vector2(34, -r + 6)])
			p.draw_colored_polygon(cr, Color("ffc93c") if unlocked else Color(0.75, 0.7, 0.72))
			p.draw_polyline(cr, Color(0.5, 0.3, 0.0, 0.6), 3.0, true)
			if unlocked:
				Art.icon(p, "skull", c, 50.0, Color(1, 1, 1, 0.95))
			else:
				Art.icon(p, "skull", c + Vector2(0, -6), 44.0, Color(0.42, 0.36, 0.42, 0.85))
				_lock(p, c + Vector2(0, 26), 11.0, Color(1, 1, 1, 0.95))
		elif not unlocked:
			_lock(p, c, 15.0, Color(1, 1, 1, 0.9))
		else:
			texts.append([c, str(i), 34, Color.WHITE, 6, col.darkened(0.45)])
		if stars > 0 or (unlocked and AD.is_cleared(id)):
			for k in 3:
				var sp := c + Vector2((float(k) - 1.0) * 26.0, -r - (14.0 if k == 1 else 6.0) - (26.0 if boss else 0.0))
				var got := k < stars
				p.draw_colored_polygon(Art.star_pts(sp + Vector2(0, 2), 14.0, 6.5), Color(0.3, 0.1, 0.2, 0.3))
				p.draw_colored_polygon(Art.star_pts(sp, 14.0, 6.5), Color("e09a00") if got else Color(0.85, 0.82, 0.85))
				p.draw_colored_polygon(Art.star_pts(sp, 10.0, 4.8), Color("ffd84d") if got else Color(0.95, 0.93, 0.95))
		if id == screen.selected:
			p.draw_arc(c, r + 10.0, 0.0, TAU, 40, Color(1, 1, 1, 0.95), 5.0, true)

	func _lock(p: Object, c: Vector2, s: float, col: Color) -> void:
		p.draw_arc(c + Vector2(0, -s * 0.35), s * 0.62, PI, TAU, 12, col, s * 0.32, true)
		p.draw_colored_polygon(Art.rrect_pts(Rect2(c + Vector2(-s, -s * 0.3), Vector2(s * 2.0, s * 1.5)), s * 0.3, 3), col)

	func _landmarks(p: Object, w: float, h: float, acc: Color, acc2: Color) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = 1000 + world
		var theme := str(AD.world(world).theme)
		for i in 9:
			var side := -1.0 if i % 2 == 0 else 1.0
			var x := w * 0.5 + side * (w * 0.5 - rng.randf_range(20.0, 70.0))
			var y := rng.randf_range(80.0, h - 220.0)
			var s := rng.randf_range(0.7, 1.2)
			match theme:
				"candy":
					p.draw_line(Vector2(x, y), Vector2(x, y + 90 * s), Color(1, 1, 1, 0.8), 8.0 * s, true)
					Art.glossy_disc(p, Vector2(x, y), 30.0 * s, acc.lerp(acc2, rng.randf()), 0.0)
					p.draw_arc(Vector2(x, y), 18.0 * s, 0.0, TAU * 0.8, 16, Color(1, 1, 1, 0.7), 5.0 * s, true)
				"ocean":
					for k in 3:
						p.draw_arc(Vector2(x + k * 14.0, y - k * 40.0), (14.0 - k * 3.0) * s, 0.0, TAU, 16, Color(1, 1, 1, 0.55), 3.0, true)
					var kelp := PackedVector2Array()
					for k in 8:
						kelp.append(Vector2(x + sin(float(k) * 0.9) * 12.0, y + 120.0 - k * 18.0 * s))
					p.draw_polyline(kelp, Color(acc.darkened(0.3), 0.7), 9.0 * s, true)
				"jungle":
					for k in 3:
						var a := -PI * 0.5 + (float(k) - 1.0) * 0.7
						var tip := Vector2(x, y) + Vector2(cos(a), sin(a)) * 70.0 * s
						p.draw_colored_polygon(PackedVector2Array([Vector2(x - 8, y), tip, Vector2(x + 8, y)]), Color(acc.darkened(0.2 + 0.1 * k), 0.75))
				"neon":
					p.draw_colored_polygon(Art.rrect_pts(Rect2(Vector2(x - 26 * s, y), Vector2(52 * s, 150 * s)), 6.0, 2), Color(0.1, 0.05, 0.25, 0.5))
					for k in 4:
						p.draw_line(Vector2(x - 14 * s, y + 20 + k * 30 * s), Vector2(x + 14 * s, y + 20 + k * 30 * s), Color(acc2, 0.7), 4.0)
				"lava":
					p.draw_colored_polygon(PackedVector2Array([Vector2(x - 60 * s, y + 80 * s), Vector2(x - 16 * s, y), Vector2(x + 16 * s, y), Vector2(x + 60 * s, y + 80 * s)]), Color(0.3, 0.12, 0.1, 0.6))
					Art.glossy_disc(p, Vector2(x, y - 8), 12.0 * s, Color("ffb03a"), 0.0)
				_:
					var sp := Vector2(x, y)
					p.draw_colored_polygon(Art.star_pts(sp, 12.0 * s, 4.0 * s, 4), Color(1, 1, 1, 0.8))
					if i % 3 == 0:
						Art.glossy_disc(p, sp + Vector2(side * -40.0, 80.0), 26.0 * s, acc2, 0.0)
						p.draw_arc(sp + Vector2(side * -40.0, 80.0), 40.0 * s, -0.3, PI + 0.3, 20, Color(1, 1, 1, 0.6), 4.0, true)

	func _dashed(p: Object, pts: PackedVector2Array, col: Color, wdt: float, dash: float, gap: float) -> void:
		var on := true
		var left := dash
		for i in range(pts.size() - 1):
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var seg := a.distance_to(b)
			var pos := 0.0
			while pos < seg:
				var step := minf(left, seg - pos)
				var q0 := a.lerp(b, pos / seg)
				var q1 := a.lerp(b, (pos + step) / seg)
				if on:
					p.draw_line(q0, q1, col, wdt, true)
				pos += step
				left -= step
				if left <= 0.0:
					on = not on
					left = dash if on else gap

	func _smooth(src: PackedVector2Array, sub: int) -> PackedVector2Array:
		var out := PackedVector2Array()
		for i in range(src.size() - 1):
			var p0: Vector2 = src[maxi(i - 1, 0)]
			var p1: Vector2 = src[i]
			var p2: Vector2 = src[i + 1]
			var p3: Vector2 = src[mini(i + 2, src.size() - 1)]
			for k in sub:
				var t := float(k) / float(sub)
				var t2 := t * t
				var t3 := t2 * t
				out.append(0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3))
		out.append(src[src.size() - 1])
		return out
