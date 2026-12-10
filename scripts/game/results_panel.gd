extends CanvasLayer
## Results screen (layer 20, works while paused): the card slides up, then score / best / stats count up
## one after another with ticks, a NEW BEST burst with confetti, then missions / achievements / unlocks
## and the PLAY AGAIN / HOME buttons. Tapping the background fast-forwards the tallies.

const Art := preload("res://scripts/game/game_art.gd")
const JellyButton := preload("res://scripts/game/jelly_button.gd")
const Pen := preload("res://scripts/game/hud_pen.gd")

signal play_again_pressed
signal home_pressed
signal next_pressed     ## v1.2 adventure: play the next level
signal map_pressed      ## v1.2 adventure: back to the world map

const CARD_W := 640.0
const T_SCORE := 0.55
const T_SCORE_LEN := 1.1
const T_BEST := 1.75
const T_STATS := 1.95
const STAT_GAP := 0.28
const T_ROWS := 3.2                  ## reward rows start (pushed back when the XP / goal sections exist)
const ROW_GAP := 0.18
const T_XP := 3.2
const XP_LEN := 1.4
const XP_H := 126.0
const GOAL_H := 96.0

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
var pen: RefCounted = Pen.new()
var fx_pen: RefCounted = Pen.new()
# XP bar: segments [{"from": f01, "to": f01, "level": int}] played back-to-back; level-ups pop in between
var _xp_segs: Array = []
var _xp_gained := 0
var _xp_level_ups := 0
var _xp_fired := 0
var _xp_title := ""
var _goal_main := ""
var _goal_sub := ""
var _y_xp := 690.0
var _y_goal := 690.0
var _y_rows := 690.0
var _t_rows := T_ROWS
var _t_goal := T_ROWS
# coins flying into the corner wallet
var _coins: Array = []               ## {p0, p1, t, delay, v}
var _coins_spawned := false
var _wallet := 0.0
var _wallet_target := 0
var _wallet_pop := 0.0
# --- v1.2 adventure layout (run.mode == "adventure", run.adventure from AdventureDirector.decorate_run)
const T_ADV_OBJ := 0.75               ## first objective row; each star flies in right after its row ticks
const ADV_STEP := 0.55
var _adv: Dictionary = {}
var _adv_fired := 0
var _adv_sfx := false
var next_btn: Control
var retry_btn: Control
var map_btn: Control
var _coin_from := Vector2(378, 612)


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
	next_btn = JellyButton.make("NEXT LEVEL", "play", Art.C_MINT, Vector2(560, 124), 46)
	retry_btn = JellyButton.make("RETRY", "restart", Color("fff3f8"), Vector2(272, 100), 36)
	map_btn = JellyButton.make("MAP", "home", Color("fff3f8"), Vector2(272, 100), 36)
	for b in [next_btn, retry_btn, map_btn]:
		card.add_child(b)
		(b as Control).visible = false
	next_btn.pressed.connect(func() -> void: next_pressed.emit())
	retry_btn.pressed.connect(func() -> void: play_again_pressed.emit())
	map_btn.pressed.connect(func() -> void: map_pressed.emit())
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
	_adv = run.get("adventure", {}) if str(run.get("mode", "")) == "adventure" and run.get("adventure") is Dictionary else {}
	_adv_fired = 0
	_adv_sfx = false
	_coin_from = Vector2(378, 612)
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
	for lu in result.get("level_ups", []):
		if lu is Dictionary:
			var rt := str(lu.get("reward_text", ""))
			_rows.push_front(["star", "Level %d!%s" % [int(lu.get("level", 0)), ("  " + rt) if rt != "" else ""], "", Art.C_GRAPE])
	for g in result.get("goals_beaten", []):
		if g is Dictionary:
			var gr := int(g.get("reward", 0))
			_rows.append(["target", "Goal reached: %s" % Art.thousands(int(g.get("score", 0))), ("+%d" % gr) if gr > 0 else "", Art.C_CORAL])
	if _rows.size() > 5:
		var extra := _rows.size() - 4
		_rows = _rows.slice(0, 4)
		_rows.append(["star", "+%d more rewards" % extra, "", Art.C_PINK])
	if not _adv.is_empty():
		_adv_setup()
	_build_xp()
	_build_goal()
	if not _adv.is_empty():
		_goal_main = ""
		_goal_sub = ""
	_coins.clear()
	_coins_spawned = false
	_wallet_target = Save.coins
	_wallet = float(maxi(0, Save.coins - int(run.get("coins", 0)) - int(result.get("daily_reward", 0)) - _row_coins()
		- int((_adv.get("granted", {}) as Dictionary).get("coins", 0) if _adv.get("granted") is Dictionary else 0)))
	_wallet_pop = 0.0
	_layout()


func _row_coins() -> int:
	var n := 0
	for m in result.get("missions", []):
		if m is Dictionary:
			n += int(m.get("reward", 0))
	n += int(result.get("goal_reward", 0))
	return n


## XP bar playback from end_run (level_before / xp_before / xp_next_before -> level / xp / xp_next).
func _build_xp() -> void:
	_xp_segs.clear()
	_xp_fired = 0
	_xp_gained = int(result.get("xp_gained", 0))
	_xp_level_ups = 0
	if not result.has("xp_gained"):
		return
	var after: Dictionary = result.get("_level_after", {})
	var lvl_after := int(result.get("level", after.get("level", 1)))
	var xp_after := int(result.get("xp", after.get("xp", 0)))
	var next_after := maxi(1, int(result.get("xp_next", after.get("xp_next", 100))))
	var before: Dictionary = result.get("_level_before", {})
	var lvl_before := int(result.get("level_before", before.get("level", lvl_after - (result.get("level_ups", []) as Array).size())))
	var xp_before := int(result.get("xp_before", before.get("xp", maxi(0, xp_after - _xp_gained))))
	var next_before := maxi(1, int(result.get("xp_next_before", before.get("xp_next", next_after))))
	_xp_title = str(after.get("title", ""))
	_xp_level_ups = maxi(0, lvl_after - lvl_before)
	if _xp_level_ups == 0:
		_xp_segs.append({"from": float(xp_before) / next_before, "to": float(xp_after) / next_after, "level": lvl_after})
	else:
		_xp_segs.append({"from": float(xp_before) / next_before, "to": 1.0, "level": lvl_before})
		for i in range(1, _xp_level_ups):
			_xp_segs.append({"from": 0.0, "to": 1.0, "level": lvl_before + i})
		_xp_segs.append({"from": 0.0, "to": float(xp_after) / next_after, "level": lvl_after})


## One-more-run pull: "Only N to beat your best!" or the next goal on the ladder.
func _build_goal() -> void:
	_goal_main = ""
	_goal_sub = ""
	var score := int(run.get("score", 0))
	var best_before := int(result.get("_best_before", result.get("best", score)))
	var ng: Dictionary = result.get("next_goal", {}) if result.get("next_goal", {}) is Dictionary else {}
	if not _new_best and best_before > score and score > 0:
		_goal_main = "Only %s to beat your best!" % Art.thousands(best_before - score + 1)
	elif _new_best:
		_goal_main = "New record - keep it rolling!"
	if not ng.is_empty() and int(ng.get("score", 0)) > 0:
		var rw := int(ng.get("reward", 0))
		_goal_sub = "Next goal: %s%s" % [Art.thousands(int(ng.get("score", 0))), ("  (+%d coins)" % rw) if rw > 0 else ""]
		if _goal_main == "":
			_goal_main = "Next goal: %s" % Art.thousands(int(ng.get("score", 0)))
			_goal_sub = ("Reward: +%d coins" % rw) if rw > 0 else str(ng.get("text", ""))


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
	_y_xp = 690.0
	_y_goal = _y_xp + (XP_H if not _xp_segs.is_empty() else 0.0)
	_y_rows = _y_goal + (GOAL_H if _goal_main != "" else 0.0)
	_t_goal = T_XP + (XP_LEN + 0.35 * _xp_level_ups if not _xp_segs.is_empty() else 0.0)
	_t_rows = _t_goal + (0.35 if _goal_main != "" else 0.0)
	if not _adv.is_empty():
		_adv_layout(rows_h)
		return
	for b in [next_btn, retry_btn, map_btn]:
		(b as Control).visible = false
	play_btn.visible = true
	home_btn.visible = true
	_card_h = _y_rows + rows_h + 270.0
	card.size = Vector2(CARD_W, _card_h)
	var by := _y_rows + rows_h + 16.0
	play_btn.position = Vector2((CARD_W - 560.0) * 0.5, by)
	home_btn.position = Vector2((CARD_W - 560.0) * 0.5, by + 136.0)


func _on_backdrop_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and (e as InputEventMouseButton).pressed and _t > 0.5 and _t < _t_rows + 0.2 * _rows.size():
		_t = maxf(_t, _t_rows + ROW_GAP * _rows.size() + 0.1)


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
	if not _adv.is_empty():
		_adv_tick()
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
	# XP bar: a tick per segment end, level-up fanfare on wraps
	if not _xp_segs.is_empty():
		while _xp_fired < _xp_segs.size() and _t >= _xp_seg_end(_xp_fired):
			if _xp_fired < _xp_segs.size() - 1:
				Audio.play_sfx("level_up" if Audio.has_sfx("level_up") else "unlock", 1.0, -2.0)
				Audio.haptic("success")
				_spawn_confetti(_card_to_screen(Vector2(CARD_W * 0.5, _y_xp + 60.0)), 40)
			_xp_fired += 1
	if not _coins_spawned and _t >= T_STATS + STAT_GAP * 3 + 0.45:
		_coins_spawned = true
		_spawn_coins()
	while _rows_fired < _rows.size() and _t >= _t_rows + ROW_GAP * _rows_fired:
		Audio.play_sfx("reward" if _rows_fired == 0 else "ui_toggle", 1.0, -4.0)
		_rows_fired += 1
	if _rows_fired >= _rows.size() and _t >= _t_rows + 0.6 and _coins.is_empty():
		_wallet = move_toward(_wallet, float(_wallet_target), maxf(1.0, absf(float(_wallet_target) - _wallet)) * delta * 4.0)
	_tick_coins(delta)
	# buttons pop in
	var bk := clampf((_t - 0.9) / 0.35, 0.0, 1.0)
	for b in [play_btn, home_btn, next_btn, retry_btn, map_btn]:
		(b as Control).modulate.a = bk
	_tick_confetti(delta)
	card.queue_redraw()
	fx.queue_redraw()


func _xp_seg_len() -> float:
	return (XP_LEN + 0.35 * _xp_level_ups) / float(maxi(_xp_segs.size(), 1))


func _xp_seg_end(i: int) -> float:
	return T_XP + _xp_seg_len() * float(i + 1)


func _card_to_screen(p: Vector2) -> Vector2:
	return card.position + p * card.scale.x


func _wallet_pos() -> Vector2:
	return Vector2(_view.x - 120.0, 64.0)


func _spawn_coins() -> void:
	var n := clampi(int(run.get("coins", 0)), 0, 14)
	if n == 0:
		return
	var from := _card_to_screen(_coin_from)
	var each := float(int(run.get("coins", 0))) / float(n)
	for i in n:
		var jitter := Vector2(_rng.randf_range(-40, 40), _rng.randf_range(-30, 30))
		_coins.append({"p0": from + jitter, "t": 0.0, "delay": i * 0.06, "v": each,
			"side": _rng.randf_range(-1.0, 1.0)})


func _tick_coins(dt: float) -> void:
	var i := _coins.size() - 1
	var target := _wallet_pos() + Vector2(-38, 0)
	while i >= 0:
		var c: Dictionary = _coins[i]
		c.t = float(c.t) + dt
		if float(c.t) - float(c.delay) >= 0.6:
			_wallet += float(c.v)
			_wallet_pop = 1.0
			Audio.play_sfx("collect", 1.3 + 0.05 * (i % 5), -14.0, 0.0)
			_coins.remove_at(i)
		i -= 1
	_wallet_pop = maxf(0.0, _wallet_pop - dt * 4.0)


func _score_now() -> int:
	var f := clampf((_t - T_SCORE) / T_SCORE_LEN, 0.0, 1.0)
	f = 1.0 - pow(1.0 - f, 3.0)
	return int(round(float(run.get("score", 0)) * f))


func _draw_card() -> void:
	pen.begin(card)
	_paint_card(pen)
	pen.end()


func _paint_card(cv: Object) -> void:
	var cw := card.size.x
	if not _adv.is_empty():
		_paint_adv(cv, cw)
		return
	var r := Rect2(Vector2(0, 48), Vector2(cw, _card_h - 48))
	Art.glossy_rrect(cv, r, 60.0, Color("fff7fb"), Color(0.29, 0.1, 0.27, 0.25), 1.8, 0.0)
	# header ribbon
	var daily_done: bool = run.get("mode", "") == "daily" and bool(run.get("daily_objective_met", false))
	var hcol := Art.C_MINT if daily_done else Art.C_PINK
	var hr := Rect2(Vector2(22, 0), Vector2(cw - 206, 116))   # leaves room for the coin pill (top right)
	Art.glossy_rrect(cv, hr, 58.0, hcol, hcol.darkened(0.4), 1.0, 1.0)
	Art.text(cv, hr.get_center(), "DAILY DONE!" if daily_done else "GAME OVER", 54, Color.WHITE, 13, hcol.darkened(0.5), 700, 1.0)
	Art.text(cv, Vector2(cw * 0.5, 158), _cause_text(), 28, Color(Art.C_TEXT, 0.7), 0, Color.BLACK, 600)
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
			cv.draw_colored_polygon(pts, Color(Art.C_LEMON, 0.22 * kk))
	Art.text(cv, Vector2(cw * 0.5, sy - 54), "SCORE", 30, Color(Art.C_TEXT, 0.55), 0, Color.BLACK, 700)
	var pop := 1.0
	if _t > T_SCORE and _t < T_SCORE + T_SCORE_LEN + 0.3:
		pop = 1.0 + 0.04 * sin(_t * 40.0) * clampf(T_SCORE + T_SCORE_LEN + 0.3 - _t, 0.0, 1.0)
	if _best_fired:
		var kb := clampf((_t - T_BEST) / 0.4, 0.0, 1.0)
		pop *= 1.0 + sin(kb * PI) * 0.18
	cv.draw_set_transform(Vector2(cw * 0.5, sy + 12), 0.0, Vector2(pop, pop))
	Art.text(cv, Vector2.ZERO, Art.thousands(_score_now()), 104, Color.WHITE, 18, Color("7a2a6a"), 700, 1.2)
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# best / new best stamp
	if _best_fired and _new_best:
		var kb := clampf((_t - T_BEST) / 0.35, 0.0, 1.0)
		var s := lerpf(2.2, 1.0, 1.0 - pow(1.0 - kb, 3.0))
		cv.draw_set_transform(Vector2(cw * 0.5, sy + 104), -0.06, Vector2(s, s))
		var sr := Rect2(Vector2(-150, -32), Vector2(300, 64))
		Art.glossy_rrect(cv, sr, 32.0, Color(Art.C_LEMON, kb), Color(Color("c98a00"), kb), kb, kb)
		Art.text(cv, Vector2.ZERO, "NEW BEST!", 40, Color(1, 1, 1, kb), 8, Color(Color("b36b00"), kb), 700)
		cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	elif not _new_best:
		var best := int(result.get("best", run.get("score", 0)))
		var bt := "BEST  " + Art.thousands(best)
		var bw := Art.text_width(bt, 32, 700)
		Art.icon(cv, "trophy", Vector2(cw * 0.5 - bw * 0.5 - 22, sy + 104), 34.0, Art.C_LEMON.darkened(0.1))
		Art.text(cv, Vector2(cw * 0.5 + 14, sy + 104), bt, 32, Color(Art.C_TEXT, 0.85), 0, Color.BLACK, 700)
	# stat tiles 2x2
	for i in _stats.size():
		var st: Array = _stats[i]
		var col := i % 2
		var row := i / 2
		var tr := Rect2(Vector2(40 + col * 290, 446 + row * 116), Vector2(270, 100))
		var t0 := T_STATS + STAT_GAP * i
		var kt := clampf((_t - t0) / 0.3, 0.0, 1.0)
		if kt <= 0.0:
			cv.draw_colored_polygon(Art.rrect_pts(tr, 30), Color(Art.C_TEXT, 0.06))
			continue
		var sc := 0.85 + 0.15 * kt + sin(kt * PI) * 0.06
		cv.draw_set_transform(tr.get_center(), 0.0, Vector2(sc, sc))
		var lr := Rect2(-tr.size * 0.5, tr.size)
		Art.glossy_rrect(cv, lr, 30.0, Color.WHITE.lerp(st[4], 0.16), Color(st[4], 0.6), 0.6, 0.5)
		Art.glossy_disc(cv, lr.position + Vector2(48, 50), 32.0, st[4], 0.0)
		Art.icon(cv, st[0], lr.position + Vector2(48, 50), 36.0, Color("fff2c0") if st[0] == "coin" else Color.WHITE)
		Art.text(cv, lr.position + Vector2(170, 32), st[1], 20, Color(Art.C_TEXT, 0.6), 0, Color.BLACK, 700)
		var v := float(st[2]) * clampf((_t - t0) / 0.45, 0.0, 1.0)
		var vs := ""
		match str(st[3]):
			"time":
				vs = Art.time_text(v)
			"coins":
				vs = "+" + Art.thousands(int(round(v)))
			_:
				vs = Art.thousands(int(round(v)))
		Art.text(cv, lr.position + Vector2(170, 66), vs, 38, Art.C_TEXT, 0, Color.BLACK, 700)
		cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_paint_xp(cv, cw)
	_paint_goal(cv, cw)
	# reward rows
	if not _rows.is_empty():
		var y0 := _y_rows
		cv.draw_line(Vector2(70, y0 - 8), Vector2(cw - 70, y0 - 8), Color(Art.C_TEXT, 0.1), 3.0, true)
		for i in _rows.size():
			var rw: Array = _rows[i]
			var t0 := _t_rows + ROW_GAP * i
			var kr := clampf((_t - t0) / 0.3, 0.0, 1.0)
			if kr <= 0.0:
				continue
			var x_off := (1.0 - (1.0 - pow(1.0 - kr, 3.0))) * 60.0
			var rr := Rect2(Vector2(40 + x_off, y0 + 8 + i * 64), Vector2(cw - 80, 56))
			var c: Color = rw[3]
			cv.draw_colored_polygon(Art.rrect_pts(rr, 28), Color(c, 0.16 * kr))
			Art.glossy_disc(cv, rr.position + Vector2(28, 28), 22.0, Color(c, kr), 0.0)
			Art.icon(cv, rw[0], rr.position + Vector2(28, 28), 26.0, Color(1, 1, 1, kr))
			var txt: String = rw[1]
			var right: String = rw[2]
			var maxw := rr.size.x - 90.0 - (90.0 if right != "" else 0.0)
			var fs := 26
			while fs > 16 and Art.text_width(txt, fs, 600) > maxw:
				fs -= 1
			var tw := Art.text_width(txt, fs, 600)
			Art.text(cv, rr.position + Vector2(64 + tw * 0.5, 28), txt, fs, Color(Art.C_TEXT, kr), 0, Color.BLACK, 600)
			if right != "":
				var rx := rr.end.x - 30.0
				Art.icon(cv, "coin", Vector2(rx, rr.position.y + 28), 30.0, Color(Art.C_GOLD, kr))
				var rtw := Art.text_width(right, 26, 700)
				Art.text(cv, Vector2(rx - 24 - rtw * 0.5, rr.position.y + 28), right, 26, Color(Color("b36b00"), kr), 0, Color.BLACK, 700)


func _paint_xp(cv: Object, cw: float) -> void:
	if _xp_segs.is_empty():
		return
	var y := _y_xp
	var k := clampf((_t - (T_XP - 0.3)) / 0.3, 0.0, 1.0)
	if k <= 0.0:
		return
	# current segment
	var seg_len := _xp_seg_len()
	var si := clampi(int(floor((_t - T_XP) / seg_len)), 0, _xp_segs.size() - 1)
	var seg: Dictionary = _xp_segs[si]
	var f := clampf((_t - T_XP - seg_len * si) / seg_len, 0.0, 1.0)
	f = 1.0 - pow(1.0 - f, 2.0)
	var fill := lerpf(float(seg.from), float(seg.to), f)
	var lvl := int(seg.level)
	if _t >= _xp_seg_end(si) and si < _xp_segs.size() - 1:
		lvl += 1
	var lvl_pop := 0.0
	for i in range(_xp_segs.size() - 1):
		var te := _xp_seg_end(i)
		if _t >= te and _t < te + 0.5:
			lvl_pop = 1.0 - (_t - te) / 0.5
	var col := Art.C_GRAPE
	var badge := Vector2(84, y + 54)
	var bs := 1.0 + 0.35 * sin(lvl_pop * PI)
	Art.glossy_disc(cv, badge, 42.0 * bs * k, col, 0.8)
	var bar := Rect2(Vector2(144, y + 62), Vector2(cw - 184, 30))
	cv.draw_colored_polygon(Art.rrect_pts(bar, 15), Color(Art.C_TEXT, 0.12 * k))
	if fill > 0.005:
		Art.vgrad_poly(cv, Art.rrect_pts(Rect2(bar.position, Vector2(maxf(30.0, bar.size.x * fill), bar.size.y)), 15),
			Color("c9a8ff"), col.darkened(0.1))
	cv.draw_polyline(Art.closed(Art.rrect_pts(bar, 15)), Color(col.darkened(0.3), 0.6 * k), 3.0, true)
	if lvl_pop > 0.0:
		cv.draw_polyline(Art.closed(Art.rrect_pts(bar.grow(8.0 * (1.0 - lvl_pop)), 20)), Color(Art.C_GOLD, lvl_pop), 4.0, true)
	Art.text(cv, badge + Vector2(0, -12), "LV", 18, Color(1, 1, 1, k), 0, Color.BLACK, 700)
	Art.text(cv, badge + Vector2(0, 12), str(lvl), 32, Color(1, 1, 1, k), 6, Color(col.darkened(0.5), k), 700)
	var xp_now := int(round(float(_xp_gained) * clampf((_t - T_XP) / (XP_LEN + 0.35 * _xp_level_ups), 0.0, 1.0)))
	Art.text(cv, Vector2(bar.position.x + 4 + Art.text_width("+%d XP" % xp_now, 30, 700) * 0.5, y + 30), "+%d XP" % xp_now, 30,
		Color(col.darkened(0.2), k), 0, Color.BLACK, 700)
	if lvl_pop > 0.0 or (_xp_level_ups > 0 and _t >= _xp_seg_end(0)):
		var lk := clampf(lvl_pop * 2.0, 0.0, 1.0) if lvl_pop > 0.0 else 1.0
		Art.text(cv, Vector2(bar.end.x - 90, y + 30), "LEVEL UP!", int(28 + 8 * lvl_pop), Color(Art.C_GOLD.darkened(0.15), k * lk), 5,
			Color(Color("7a3d00"), k * lk), 700)
	elif _xp_title != "":
		Art.text(cv, Vector2(bar.end.x - Art.text_width(_xp_title, 24, 700) * 0.5 - 4, y + 30), _xp_title, 24, Color(Art.C_TEXT, 0.6 * k), 0, Color.BLACK, 700)


func _paint_goal(cv: Object, cw: float) -> void:
	if _goal_main == "":
		return
	var k := clampf((_t - _t_goal) / 0.35, 0.0, 1.0)
	if k <= 0.0:
		return
	var y := _y_goal
	var s := 0.85 + 0.15 * k + sin(k * PI) * 0.05
	var c := Vector2(cw * 0.5, y + 44)
	cv.draw_set_transform(c, -0.015, Vector2(s, s))
	var r := Rect2(Vector2(-(cw - 80) * 0.5, -40), Vector2(cw - 80, 80))
	var col := Art.C_CORAL
	Art.glossy_rrect(cv, r, 30.0, Color(Color("fff1e6"), k), Color(col, k), 0.6 * k, 0.6 * k)
	Art.glossy_disc(cv, Vector2(r.position.x + 42, 0), 26.0, Color(col, k), 0.0)
	Art.icon(cv, "target", Vector2(r.position.x + 42, 0), 30.0, Color(1, 1, 1, k))
	var ty := -12.0 if _goal_sub != "" else 0.0
	var fs := 30
	while fs > 18 and Art.text_width(_goal_main, fs, 700) > r.size.x - 110.0:
		fs -= 1
	Art.text(cv, Vector2(r.position.x + 82 + Art.text_width(_goal_main, fs, 700) * 0.5, ty), _goal_main, fs, Color(col.darkened(0.35), k), 0, Color.BLACK, 700)
	if _goal_sub != "":
		Art.text(cv, Vector2(r.position.x + 82 + Art.text_width(_goal_sub, 22, 700) * 0.5, 20), _goal_sub, 22, Color(Art.C_TEXT, 0.7 * k), 0, Color.BLACK, 700)
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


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
	fx_pen.begin(fx)
	_paint_fx(fx_pen)
	fx_pen.end()


func _paint_fx(fp: Object) -> void:
	# wallet pill (top-right) that the run's coins fly into
	if _coins_spawned or _t > T_STATS + STAT_GAP * 3:
		var wa := clampf((_t - (T_STATS + STAT_GAP * 3)) / 0.3, 0.0, 1.0)
		var wp := _wallet_pos()
		var ws := 1.0 + 0.18 * _wallet_pop
		fp.draw_set_transform(wp, 0.0, Vector2(ws, ws))
		var wt := Art.thousands(int(round(_wallet)))
		var w := Art.text_width(wt, 30, 700) + 84.0
		var r := Rect2(Vector2(-w * 0.5, -28), Vector2(w, 56))
		Art.glossy_rrect(fp, r, 28.0, Color(Color("fff7fb"), wa), Color(Color("b36b00"), wa), 0.8 * wa, wa)
		Art.icon(fp, "coin", Vector2(r.position.x + 30, 0), 40.0, Color(Art.C_GOLD, wa))
		Art.text(fp, Vector2(r.position.x + 56 + Art.text_width(wt, 30, 700) * 0.5, 0), wt, 30, Color(Art.C_TEXT, wa), 0, Color.BLACK, 700)
		fp.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var target := _wallet_pos() + Vector2(-38, 0)
	for c in _coins:
		var lt := float(c.t) - float(c.delay)
		if lt < 0.0:
			continue
		var f := clampf(lt / 0.6, 0.0, 1.0)
		var e := f * f
		var p0: Vector2 = c.p0
		var ctrl := Vector2(lerpf(p0.x, target.x, 0.3) + float(c.side) * 120.0, minf(p0.y, target.y) - 60.0)
		var q := p0.lerp(ctrl, e).lerp(ctrl.lerp(target, e), e)
		var sz := lerpf(34.0, 24.0, e) * (1.0 + 0.3 * sin(minf(lt / 0.15, 1.0) * PI))
		Art.icon(fp, "coin", q, sz, Art.C_GOLD)
	for c in _confetti:
		var a := clampf(float(c.life) / 0.5, 0.0, 1.0)
		var s: float = c.s
		var flip := absf(sin(float(c.r) * 1.7))
		fp.draw_set_transform(c.p, c.r, Vector2(1.0, 0.35 + 0.65 * flip))
		fp.draw_colored_polygon(Art.rrect_pts(Rect2(Vector2(-s * 0.5, -s * 0.3), Vector2(s, s * 0.6)), s * 0.15, 2), Color(c.c, a))
	fp.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# ====================================================================== v1.2 adventure layout

func _adv_setup() -> void:
	_best_fired = true      # adventure runs never compare against the endless best
	_new_best = false
	_stats = []
	var g: Dictionary = _adv.get("granted", {}) if _adv.get("granted") is Dictionary else {}
	var rw: Dictionary = _adv.get("reward", {}) if _adv.get("reward") is Dictionary else {}
	var head: Array = []
	var coins := int(g.get("coins", rw.get("coins", 0)))
	if coins > 0:
		head.append(["coin", "Boss reward!" if bool(_adv.get("boss", false)) else ("Level reward" if bool(_adv.get("first_clear", false)) else "Star bonus"), "+%d" % coins, Art.C_GOLD])
	var tokens := int(g.get("tokens", rw.get("tokens", 0)))
	if tokens > 0:
		head.append(["star", "+%d capsule token%s" % [tokens, "s" if tokens > 1 else ""], "", Art.C_GRAPE])
	var chests: Array = g.get("chests", [rw.get("chest")] if rw.has("chest") else [])
	for c in chests:
		head.append(["trophy", "%s chest!" % str(c).capitalize(), "", Art.C_CORAL])
	if int(_adv.get("unlocked_world", 0)) > 0:
		head.append(["star", "World %d unlocked!" % int(_adv.unlocked_world), "", Art.C_MINT])
	if bool(_adv.get("new_best", false)) and not bool(_adv.get("first_clear", false)):
		head.append(["trophy", "New level best!", "", Art.C_LEMON])
	_rows = head + _rows
	if _rows.size() > 5:
		var extra := _rows.size() - 4
		_rows = _rows.slice(0, 4)
		_rows.append(["star", "+%d more rewards" % extra, "", Art.C_PINK])
	_coin_from = Vector2(CARD_W * 0.5, 620)


func _adv_layout(rows_h: float) -> void:
	_y_xp = 670.0
	_y_goal = _y_xp + (XP_H if not _xp_segs.is_empty() else 0.0)
	_y_rows = _y_goal
	_t_goal = T_XP + (XP_LEN + 0.35 * _xp_level_ups if not _xp_segs.is_empty() else 0.0)
	_t_rows = _t_goal
	var fin := bool(_adv.get("finished", false))
	var has_next := fin and bool(_adv.get("next_unlocked", false)) and str(_adv.get("next_id", "")) != ""
	_card_h = _y_rows + rows_h + (270.0 if has_next else 150.0)
	card.size = Vector2(CARD_W, _card_h)
	var by := _y_rows + rows_h + 16.0
	play_btn.visible = false
	home_btn.visible = false
	next_btn.visible = has_next
	retry_btn.visible = true
	map_btn.visible = true
	var x0 := (CARD_W - 560.0) * 0.5
	if has_next:
		next_btn.position = Vector2(x0, by)
		by += 136.0
	retry_btn.position = Vector2(x0, by)
	map_btn.position = Vector2(x0 + 288.0, by)


func _adv_star_t(i: int) -> float:
	return T_ADV_OBJ + ADV_STEP * float(i) + 0.25


func _adv_tick() -> void:
	if not _adv_sfx and _t >= 0.35:
		_adv_sfx = true
		var fin := bool(_adv.get("finished", false))
		var id := "level_complete" if fin else "level_fail"
		if Audio.has_sfx(id):
			Audio.play_sfx(id)
		else:
			Audio.play_sfx("milestone" if fin else "game_over")
	var mask := int(_adv.get("mask", 0))
	while _adv_fired < 3 and _t >= _adv_star_t(_adv_fired):
		var i := _adv_fired
		_adv_fired += 1
		if mask & (1 << i):
			var sid := "star_%d" % (i + 1)
			Audio.play_sfx(sid if Audio.has_sfx(sid) else "reward", 1.0, -2.0)
			Audio.haptic("light" if i < 2 else "success")
			_spawn_confetti(_card_to_screen(_adv_star_pos(i)), 18 if i < 2 or mask != 7 else 80)
		else:
			Audio.play_sfx("ui_toggle", 0.8, -10.0)


func _adv_star_pos(i: int) -> Vector2:
	return Vector2(CARD_W * 0.5 + (float(i) - 1.0) * 150.0, 268.0 - (20.0 if i == 1 else 0.0))


func _paint_adv(cv: Object, cw: float) -> void:
	var fin := bool(_adv.get("finished", false))
	var boss := bool(_adv.get("boss", false))
	var r := Rect2(Vector2(0, 48), Vector2(cw, _card_h - 48))
	Art.glossy_rrect(cv, r, 60.0, Color("fff7fb"), Color(0.29, 0.1, 0.27, 0.25), 1.8, 0.0)
	var hcol := (Art.C_GOLD if boss else Art.C_MINT) if fin else Art.C_CORAL
	# header pill sits left of the corner coin wallet (which overlaps the card's top-right)
	var hr := Rect2(Vector2(22, 0), Vector2(cw - 206, 116))
	Art.glossy_rrect(cv, hr, 58.0, hcol, hcol.darkened(0.4), 1.0, 1.0)
	var title := ("BOSS DEFEATED!" if boss else "LEVEL CLEAR!") if fin else "LEVEL FAILED"
	var tsz := 54
	while tsz > 34 and Art.text_width(title, tsz, 700) > hr.size.x - 56.0:
		tsz -= 2
	Art.text(cv, hr.get_center(), title, tsz, Color.WHITE, 12, hcol.darkened(0.5), 700, 1.0)
	var lab := "%d-%s  %s" % [int(_adv.get("world", 1)), "B" if boss else str(int(_adv.get("index", 1))), str(_adv.get("name", ""))]
	Art.text(cv, Vector2(cw * 0.5, 156), lab, 30, Color(Art.C_TEXT, 0.75), 0, Color.BLACK, 700)
	# stars
	var mask := int(_adv.get("mask", 0))
	for i in 3:
		var c := _adv_star_pos(i)
		var big := 64.0 if i == 1 else 54.0
		var empty := Art.star_pts(c + Vector2(0, 5), big, big * 0.48)
		cv.draw_colored_polygon(empty, Color(0.35, 0.2, 0.32, 0.12))
		cv.draw_colored_polygon(Art.star_pts(c, big, big * 0.48), Color(0.86, 0.8, 0.85))
		cv.draw_colored_polygon(Art.star_pts(c, big * 0.8, big * 0.38), Color(0.93, 0.89, 0.92))
		var t0 := _adv_star_t(i)
		if not (mask & (1 << i)) or _t < t0:
			continue
		var k := clampf((_t - t0) / 0.38, 0.0, 1.0)
		var e := 1.0 + 2.70158 * pow(k - 1.0, 3.0) + 1.70158 * pow(k - 1.0, 2.0)   # ease-out-back
		var sc := lerpf(2.4, 1.0, e)
		var rot := lerpf(-0.9, 0.0, e)
		var fly := Vector2(0, -120.0 * (1.0 - e))
		cv.draw_set_transform(c + fly, rot, Vector2(sc, sc))
		var a := clampf(k * 3.0, 0.0, 1.0)
		cv.draw_colored_polygon(Art.star_pts(Vector2(0, 6), big, big * 0.48), Color(0.6, 0.35, 0.0, 0.3 * a))
		cv.draw_colored_polygon(Art.star_pts(Vector2.ZERO, big, big * 0.48), Color(Color("e09a00"), a))
		Art.vgrad_poly(cv, Art.star_pts(Vector2.ZERO, big * 0.84, big * 0.4), Color(Color("fff08a"), a), Color(Art.C_GOLD, a))
		cv.draw_colored_polygon(Art.star_pts(Vector2(-big * 0.16, -big * 0.2), big * 0.22, big * 0.1), Color(1, 1, 1, 0.75 * a))
		cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# objectives
	var objs: Array = _adv.get("objectives", [])
	for i in objs.size():
		var o: Dictionary = objs[i]
		var t0 := T_ADV_OBJ + ADV_STEP * float(i)
		var kr := clampf((_t - t0) / 0.3, 0.0, 1.0)
		var rr := Rect2(Vector2(44, 372 + i * 66), Vector2(cw - 88, 56))
		if kr <= 0.0:
			cv.draw_colored_polygon(Art.rrect_pts(rr, 28), Color(Art.C_TEXT, 0.05))
			continue
		var done := bool(o.get("done", false))
		var col := Art.C_MINT if done else Color(0.7, 0.64, 0.7)
		cv.draw_colored_polygon(Art.rrect_pts(rr, 28), Color(col, (0.2 if done else 0.12) * kr))
		var ic := rr.position + Vector2(28, 28)
		var pop := 1.0 + 0.3 * sin(clampf((_t - t0) / 0.25, 0.0, 1.0) * PI) if done else 1.0
		cv.draw_set_transform(ic, 0.0, Vector2(pop, pop))
		Art.glossy_disc(cv, Vector2.ZERO, 22.0, Color(col, kr), 0.0)
		if done:
			Art.icon(cv, "check", Vector2.ZERO, 26.0, Color(1, 1, 1, kr))
		else:
			cv.draw_line(Vector2(-8, 0), Vector2(8, 0), Color(1, 1, 1, kr), 5.0, true)
		cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		var txt := str(o.get("text", ""))
		var right := _adv_obj_value(o)
		var fs := 26
		while fs > 16 and Art.text_width(txt, fs, 600) > rr.size.x - 170.0:
			fs -= 1
		var tw := Art.text_width(txt, fs, 600)
		Art.text(cv, rr.position + Vector2(64 + tw * 0.5, 28), txt, fs, Color(Art.C_TEXT, kr * (1.0 if done else 0.7)), 0, Color.BLACK, 600)
		if right != "":
			var rtw := Art.text_width(right, 24, 700)
			Art.text(cv, Vector2(rr.end.x - 22.0 - rtw * 0.5, rr.position.y + 28), right, 24, Color(col.darkened(0.35), kr), 0, Color.BLACK, 700)
	# score line
	var sy := 610.0
	var st := "SCORE  " + Art.thousands(_score_now())
	Art.text(cv, Vector2(cw * 0.5, sy), st, 40, Color.WHITE, 10, Color("7a2a6a"), 700, 1.0)
	_paint_xp(cv, cw)
	# reward rows (same look as the endless panel)
	if not _rows.is_empty():
		var y0 := _y_rows
		cv.draw_line(Vector2(70, y0 - 8), Vector2(cw - 70, y0 - 8), Color(Art.C_TEXT, 0.1), 3.0, true)
		for i in _rows.size():
			var rw: Array = _rows[i]
			var t1 := _t_rows + ROW_GAP * i
			var kr2 := clampf((_t - t1) / 0.3, 0.0, 1.0)
			if kr2 <= 0.0:
				continue
			var x_off := pow(1.0 - kr2, 3.0) * 60.0
			var rr2 := Rect2(Vector2(40 + x_off, y0 + 8 + i * 64), Vector2(cw - 80, 56))
			var c2: Color = rw[3]
			cv.draw_colored_polygon(Art.rrect_pts(rr2, 28), Color(c2, 0.16 * kr2))
			Art.glossy_disc(cv, rr2.position + Vector2(28, 28), 22.0, Color(c2, kr2), 0.0)
			Art.icon(cv, rw[0], rr2.position + Vector2(28, 28), 26.0, Color(1, 1, 1, kr2))
			var txt2: String = rw[1]
			var right2: String = rw[2]
			var fs2 := 26
			while fs2 > 16 and Art.text_width(txt2, fs2, 600) > rr2.size.x - 90.0 - (90.0 if right2 != "" else 0.0):
				fs2 -= 1
			var tw2 := Art.text_width(txt2, fs2, 600)
			Art.text(cv, rr2.position + Vector2(64 + tw2 * 0.5, 28), txt2, fs2, Color(Art.C_TEXT, kr2), 0, Color.BLACK, 600)
			if right2 != "":
				var rx := rr2.end.x - 30.0
				Art.icon(cv, "coin", Vector2(rx, rr2.position.y + 28), 30.0, Color(Art.C_GOLD, kr2))
				var rtw2 := Art.text_width(right2, 26, 700)
				Art.text(cv, Vector2(rx - 24 - rtw2 * 0.5, rr2.position.y + 28), right2, 26, Color(Color("b36b00"), kr2), 0, Color.BLACK, 700)


func _adv_obj_value(o: Dictionary) -> String:
	var ty := str(o.get("type", ""))
	var v := int(o.get("value", 0))
	var tg := int(o.get("target", 1))
	match ty:
		"finish":
			return ""
		"no_hit", "no_hit_boss":
			return "%d hit%s" % [v, "" if v == 1 else "s"] if v > 0 else ""
		"time":
			return Art.time_text(float(v)) if bool(_adv.get("finished", false)) else ""
	return "%d/%d" % [mini(v, 9999), tg]
