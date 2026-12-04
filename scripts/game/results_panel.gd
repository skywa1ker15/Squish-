extends CanvasLayer
## Results screen (layer 20, works while paused): the card slides up, then score / best / stats count up
## one after another with ticks, a NEW BEST burst with confetti, then missions / achievements / unlocks
## and the PLAY AGAIN / HOME buttons. Tapping the background fast-forwards the tallies.

const Art := preload("res://scripts/game/game_art.gd")
const JellyButton := preload("res://scripts/game/jelly_button.gd")

signal play_again_pressed
signal home_pressed

const CARD_W := 640.0
const T_SCORE := 0.55
const T_SCORE_LEN := 1.1
const T_BEST := 1.75
const T_STATS := 1.95
const STAT_GAP := 0.28
const T_ROWS := 3.2
const ROW_GAP := 0.18

var backdrop: ColorRect
var card: Control
var fx: Control
var play_btn: Control
var home_btn: Control

var run: Dictionary = {}
var result: Dictionary = {}
var daily: Dictionary = {}
var shown := false
var _t := 0.0
var _rows: Array = []                ## [icon, text, right_text, colour]
var _stats: Array = []               ## [icon, label, value(float), format, colour]
var _new_best := false
var _best_fired := false
var _last_tick := -1.0
var _stat_fired := 0
var _rows_fired := 0
var _confetti: Array = []
var _rng := RandomNumberGenerator.new()
var _view := Vector2(Tuning.VIEW_W, Tuning.VIEW_H)
var _card_h := 1000.0
var _score_y := 284.0


func _init() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	backdrop = ColorRect.new()
	backdrop.color = Color(0.13, 0.03, 0.12, 0.55)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.gui_input.connect(_on_backdrop_input)
	add_child(backdrop)
	card = Control.new()
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.gui_input.connect(_on_backdrop_input)
	card.draw.connect(_draw_card)
	add_child(card)
	fx = Control.new()
	fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	fx.draw.connect(_draw_fx)
	add_child(fx)
	play_btn = JellyButton.make("PLAY AGAIN", "restart", Art.C_MINT, Vector2(560, 124), 46)
	home_btn = JellyButton.make("HOME", "home", Color("fff3f8"), Vector2(560, 100), 38)
	card.add_child(play_btn)
	card.add_child(home_btn)
	play_btn.pressed.connect(func() -> void: play_again_pressed.emit())
	home_btn.pressed.connect(func() -> void: home_pressed.emit())
	_rng.seed = 1234


## run: RunState.to_run_dict() (+daily_objective_met), res: Progress.end_run() result.
func show_results(p_run: Dictionary, p_result: Dictionary, p_daily: Dictionary) -> void:
	run = p_run
	result = p_result
	daily = p_daily
	shown = true
	visible = true
	_t = 0.0
	_best_fired = false
	_last_tick = -1.0
	_stat_fired = 0
	_rows_fired = 0
	_confetti.clear()
	_new_best = bool(result.get("new_best", false))
	_stats = [
		["clock", "TIME", float(run.get("time", 0.0)), "time", Art.C_SKY],
		["drop", "DROPLETS", float(run.get("droplets", 0)), "int", Art.C_MINT],
		["flame", "BEST COMBO", float(run.get("best_combo", 0)), "int", Art.C_CORAL],
		["coin", "COINS", float(run.get("coins", 0)), "coins", Art.C_GOLD],
	]
	_rows = []
	if bool(run.get("daily_objective_met", false)) and run.get("mode", "") == "daily":
		var dr := int(result.get("daily_reward", 0))
		_rows.append(["check", "Daily challenge complete!", ("+%d" % dr) if dr > 0 else "", Art.C_MINT])
	for m in result.get("missions", []):
		if m is Dictionary:
			_rows.append(["target", str(m.get("desc", "Mission complete")), "+%d" % int(m.get("reward", 0)) if int(m.get("reward", 0)) > 0 else "", Art.C_SKY])
	for a in result.get("achievements", []):
		if a is Dictionary:
			_rows.append(["trophy", str(a.get("name", a.get("title", "Achievement"))), "", Art.C_LEMON])
	for u in result.get("unlocks", []):
		if u is Dictionary:
			var kind := str(u.get("kind", ""))
			var item: Dictionary = GameData.get_item(kind, str(u.get("id", "")))
			_rows.append(["star", "Unlocked %s: %s" % [_kind_name(kind), str(item.get("name", u.get("id", "")))], "", Art.C_GRAPE])
	if _rows.size() > 5:
		var extra := _rows.size() - 4
		_rows = _rows.slice(0, 4)
		_rows.append(["star", "+%d more rewards" % extra, "", Art.C_PINK])
	_layout()


func _kind_name(kind: String) -> String:
	match kind:
		"skin":
			return "skin"
		"eyes":
			return "eyes"
		"trail":
			return "trail"
		"effect":
			return "effect"
		"theme":
			return "theme"
	return "item"


func hide_results() -> void:
	shown = false
	visible = false


func _layout() -> void:
	_view = get_viewport().get_visible_rect().size if is_inside_tree() else Vector2(Tuning.VIEW_W, Tuning.VIEW_H)
	var rows_h := 0.0 if _rows.is_empty() else 24.0 + _rows.size() * 64.0
	_card_h = 690.0 + rows_h + 270.0
	card.size = Vector2(CARD_W, _card_h)
	var by := 690.0 + rows_h + 16.0
	play_btn.position = Vector2((CARD_W - 560.0) * 0.5, by)
	home_btn.position = Vector2((CARD_W - 560.0) * 0.5, by + 136.0)


func _on_backdrop_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and (e as InputEventMouseButton).pressed and _t > 0.5 and _t < T_ROWS + 0.2 * _rows.size():
		_t = maxf(_t, T_ROWS + ROW_GAP * _rows.size() + 0.1)


func _process(delta: float) -> void:
	if not shown:
		return
	_t += delta
	# slide in from below with an elastic settle
	var k := clampf(_t / 0.6, 0.0, 1.0)
	var e := 1.0 - pow(2.0, -10.0 * k) * cos(k * PI * 2.2)
	var sc := minf(1.0, (_view.y - 40.0) / _card_h)
	card.pivot_offset = Vector2(CARD_W * 0.5, 0.0)
	card.scale = Vector2(sc, sc)
	var top := maxf(20.0, (_view.y - _card_h * sc) * 0.5)
	card.position = Vector2((_view.x - CARD_W) * 0.5, lerpf(_view.y + 40.0, top, e))
	backdrop.modulate.a = clampf(_t / 0.4, 0.0, 1.0)
	# count-up ticks
	if _t > T_SCORE and _t < T_SCORE + T_SCORE_LEN and _t - _last_tick > 0.075:
		_last_tick = _t
		var f := (_t - T_SCORE) / T_SCORE_LEN
		Audio.play_sfx("collect", 0.9 + f * 0.8, -15.0, 0.0)
	if not _best_fired and _t >= T_BEST:
		_best_fired = true
		if _new_best:
			Audio.play_sfx("new_best")
			Audio.haptic("success")
			_spawn_confetti(Vector2(_view.x * 0.5, card.position.y + _score_y * card.scale.y), 90)
		else:
			Audio.play_sfx("milestone", 0.9, -6.0)
	while _stat_fired < _stats.size() and _t >= T_STATS + STAT_GAP * _stat_fired:
		Audio.play_sfx("combo", 1.0 + 0.12 * _stat_fired, -8.0, 0.0)
		_stat_fired += 1
	while _rows_fired < _rows.size() and _t >= T_ROWS + ROW_GAP * _rows_fired:
		Audio.play_sfx("reward" if _rows_fired == 0 else "ui_toggle", 1.0, -4.0)
		_rows_fired += 1
	# buttons pop in
	var bk := clampf((_t - 0.9) / 0.35, 0.0, 1.0)
	for b in [play_btn, home_btn]:
		(b as Control).modulate.a = bk
	_tick_confetti(delta)
	card.queue_redraw()
	fx.queue_redraw()


func _score_now() -> int:
	var f := clampf((_t - T_SCORE) / T_SCORE_LEN, 0.0, 1.0)
	f = 1.0 - pow(1.0 - f, 3.0)
	return int(round(float(run.get("score", 0)) * f))


func _draw_card() -> void:
	var cw := card.size.x
	var r := Rect2(Vector2(0, 48), Vector2(cw, _card_h - 48))
	Art.glossy_rrect(card, r, 60.0, Color("fff7fb"), Color(0.29, 0.1, 0.27, 0.25), 1.8, 0.0)
	# header ribbon
	var daily_done: bool = run.get("mode", "") == "daily" and bool(run.get("daily_objective_met", false))
	var hcol := Art.C_MINT if daily_done else Art.C_PINK
	var hr := Rect2(Vector2(70, 0), Vector2(cw - 140, 116))
	Art.glossy_rrect(card, hr, 58.0, hcol, hcol.darkened(0.4), 1.0, 1.0)
	Art.text(card, hr.get_center(), "DAILY DONE!" if daily_done else "GAME OVER", 62, Color.WHITE, 13, hcol.darkened(0.5), 700, 1.0)
	Art.text(card, Vector2(cw * 0.5, 158), _cause_text(), 28, Color(Art.C_TEXT, 0.7), 0, Color.BLACK, 600)
	# score
	var sy := _score_y
	if _new_best and _t >= T_BEST:
		var kk := clampf((_t - T_BEST) / 0.5, 0.0, 1.0)
		for i in 14:
			var a := TAU * i / 14.0 + _t * 0.5
			var r0 := 70.0
			var r1 := 70.0 + 150.0 * kk
			var pts := PackedVector2Array([Vector2(cw * 0.5, sy) + Vector2(cos(a - 0.09), sin(a - 0.09)) * r0,
				Vector2(cw * 0.5, sy) + Vector2(cos(a - 0.12), sin(a - 0.12)) * r1,
				Vector2(cw * 0.5, sy) + Vector2(cos(a + 0.12), sin(a + 0.12)) * r1,
				Vector2(cw * 0.5, sy) + Vector2(cos(a + 0.09), sin(a + 0.09)) * r0])
			card.draw_colored_polygon(pts, Color(Art.C_LEMON, 0.22 * kk))
	Art.text(card, Vector2(cw * 0.5, sy - 54), "SCORE", 30, Color(Art.C_TEXT, 0.55), 0, Color.BLACK, 700)
	var pop := 1.0
	if _t > T_SCORE and _t < T_SCORE + T_SCORE_LEN + 0.3:
		pop = 1.0 + 0.04 * sin(_t * 40.0) * clampf(T_SCORE + T_SCORE_LEN + 0.3 - _t, 0.0, 1.0)
	if _best_fired:
		var kb := clampf((_t - T_BEST) / 0.4, 0.0, 1.0)
		pop *= 1.0 + sin(kb * PI) * 0.18
	card.draw_set_transform(Vector2(cw * 0.5, sy + 12), 0.0, Vector2(pop, pop))
	Art.text(card, Vector2.ZERO, Art.thousands(_score_now()), 104, Color.WHITE, 18, Color("7a2a6a"), 700, 1.2)
	card.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# best / new best stamp
	if _best_fired and _new_best:
		var kb := clampf((_t - T_BEST) / 0.35, 0.0, 1.0)
		var s := lerpf(2.2, 1.0, 1.0 - pow(1.0 - kb, 3.0))
		card.draw_set_transform(Vector2(cw * 0.5, sy + 104), -0.06, Vector2(s, s))
		var sr := Rect2(Vector2(-150, -32), Vector2(300, 64))
		Art.glossy_rrect(card, sr, 32.0, Color(Art.C_LEMON, kb), Color(Color("c98a00"), kb), kb, kb)
		Art.text(card, Vector2.ZERO, "NEW BEST!", 40, Color(1, 1, 1, kb), 8, Color(Color("b36b00"), kb), 700)
		card.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	elif not _new_best:
		var best := int(result.get("best", run.get("score", 0)))
		var bt := "BEST  " + Art.thousands(best)
		var bw := Art.text_width(bt, 32, 700)
		Art.icon(card, "trophy", Vector2(cw * 0.5 - bw * 0.5 - 22, sy + 104), 34.0, Art.C_LEMON.darkened(0.1))
		Art.text(card, Vector2(cw * 0.5 + 14, sy + 104), bt, 32, Color(Art.C_TEXT, 0.85), 0, Color.BLACK, 700)
	# stat tiles 2x2
	for i in _stats.size():
		var st: Array = _stats[i]
		var col := i % 2
		var row := i / 2
		var tr := Rect2(Vector2(40 + col * 290, 446 + row * 116), Vector2(270, 100))
		var t0 := T_STATS + STAT_GAP * i
		var kt := clampf((_t - t0) / 0.3, 0.0, 1.0)
		if kt <= 0.0:
			card.draw_colored_polygon(Art.rrect_pts(tr, 30), Color(Art.C_TEXT, 0.06))
			continue
		var sc := 0.85 + 0.15 * kt + sin(kt * PI) * 0.06
		card.draw_set_transform(tr.get_center(), 0.0, Vector2(sc, sc))
		var lr := Rect2(-tr.size * 0.5, tr.size)
		Art.glossy_rrect(card, lr, 30.0, Color.WHITE.lerp(st[4], 0.16), Color(st[4], 0.6), 0.6, 0.5)
		Art.glossy_disc(card, lr.position + Vector2(48, 50), 32.0, st[4], 0.0)
		Art.icon(card, st[0], lr.position + Vector2(48, 50), 36.0, Color("fff2c0") if st[0] == "coin" else Color.WHITE)
		Art.text(card, lr.position + Vector2(170, 32), st[1], 20, Color(Art.C_TEXT, 0.6), 0, Color.BLACK, 700)
		var v := float(st[2]) * clampf((_t - t0) / 0.45, 0.0, 1.0)
		var vs := ""
		match str(st[3]):
			"time":
				vs = Art.time_text(v)
			"coins":
				vs = "+" + Art.thousands(int(round(v)))
			_:
				vs = Art.thousands(int(round(v)))
		Art.text(card, lr.position + Vector2(170, 66), vs, 38, Art.C_TEXT, 0, Color.BLACK, 700)
		card.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# reward rows
	if not _rows.is_empty():
		var y0 := 690.0
		card.draw_line(Vector2(70, y0 - 8), Vector2(cw - 70, y0 - 8), Color(Art.C_TEXT, 0.1), 3.0, true)
		for i in _rows.size():
			var rw: Array = _rows[i]
			var t0 := T_ROWS + ROW_GAP * i
			var kr := clampf((_t - t0) / 0.3, 0.0, 1.0)
			if kr <= 0.0:
				continue
			var x_off := (1.0 - (1.0 - pow(1.0 - kr, 3.0))) * 60.0
			var rr := Rect2(Vector2(40 + x_off, y0 + 8 + i * 64), Vector2(cw - 80, 56))
			var c: Color = rw[3]
			card.draw_colored_polygon(Art.rrect_pts(rr, 28), Color(c, 0.16 * kr))
			Art.glossy_disc(card, rr.position + Vector2(28, 28), 22.0, Color(c, kr), 0.0)
			Art.icon(card, rw[0], rr.position + Vector2(28, 28), 26.0, Color(1, 1, 1, kr))
			var txt: String = rw[1]
			var right: String = rw[2]
			var maxw := rr.size.x - 90.0 - (90.0 if right != "" else 0.0)
			var fs := 26
			while fs > 16 and Art.text_width(txt, fs, 600) > maxw:
				fs -= 1
			var tw := Art.text_width(txt, fs, 600)
			Art.text(card, rr.position + Vector2(64 + tw * 0.5, 28), txt, fs, Color(Art.C_TEXT, kr), 0, Color.BLACK, 600)
			if right != "":
				var rx := rr.end.x - 30.0
				Art.icon(card, "coin", Vector2(rx, rr.position.y + 28), 30.0, Color(Art.C_GOLD, kr))
				var rtw := Art.text_width(right, 26, 700)
				Art.text(card, Vector2(rx - 24 - rtw * 0.5, rr.position.y + 28), right, 26, Color(Color("b36b00"), kr), 0, Color.BLACK, 700)


func _cause_text() -> String:
	var c := str(run.get("death_cause", ""))
	match c:
		"":
			return "Nice run!"
		"Crushed":
			return "Squished flat!"
		"Fell behind":
			return "Left behind by the scroll!"
	return "Popped by the %s" % c


func _spawn_confetti(at: Vector2, n: int) -> void:
	var cols := [Art.C_PINK, Art.C_MINT, Art.C_SKY, Art.C_LEMON, Art.C_GRAPE, Art.C_CORAL]
	for i in n:
		var a := _rng.randf_range(-PI, 0.0)
		var sp := _rng.randf_range(380.0, 1100.0)
		_confetti.append({"p": at, "v": Vector2(cos(a), sin(a)) * sp, "r": _rng.randf() * TAU, "w": _rng.randf_range(-9.0, 9.0),
			"c": cols[i % cols.size()], "s": _rng.randf_range(8.0, 15.0), "life": _rng.randf_range(1.6, 2.6)})


func _tick_confetti(dt: float) -> void:
	var i := _confetti.size() - 1
	while i >= 0:
		var c: Dictionary = _confetti[i]
		c.v = (c.v as Vector2) * (1.0 - 1.6 * dt) + Vector2(0, 900.0 * dt)
		c.p = (c.p as Vector2) + (c.v as Vector2) * dt
		c.r = float(c.r) + float(c.w) * dt
		c.life = float(c.life) - dt
		if float(c.life) <= 0.0:
			_confetti.remove_at(i)
		i -= 1


func _draw_fx() -> void:
	for c in _confetti:
		var a := clampf(float(c.life) / 0.5, 0.0, 1.0)
		var s: float = c.s
		var flip := absf(sin(float(c.r) * 1.7))
		fx.draw_set_transform(c.p, c.r, Vector2(1.0, 0.35 + 0.65 * flip))
		fx.draw_colored_polygon(Art.rrect_pts(Rect2(Vector2(-s * 0.5, -s * 0.3), Vector2(s, s * 0.6)), s * 0.15, 2), Color(c.c, a))
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
