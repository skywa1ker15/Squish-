extends CanvasLayer
## In-game HUD (layer 10): score with bouncy count-up + streak chip, best, HP hearts, gooey energy bar, fever
## meter, combo badge, multi (2x) timer, daily objective, run-event chip, SPLIT / SQUEEZE (+ dash charge ring) /
## PAUSE buttons, banners (milestones, zones, events, fever), CLOSE! / PERFECT! popups whose points fly into the
## score counter, optional FPS.
## Performance: every widget draws through a batching Pen (one triangle batch per shape run, see hud_pen.gd) and
## only redraws when something it shows changed; springs/pulses animate the Control's scale/rotation/modulate
## instead of redrawing. Widgets ignore the mouse: the InputController tracks touches per index and asks
## button_at() so a held SQUEEZE works while another finger drags.

const Art := preload("res://scripts/game/game_art.gd")
const Pen := preload("res://scripts/game/hud_pen.gd")

var run: RefCounted = null            ## RunState
var player: Node = null               ## PlayerController
var daily: Dictionary = {}            ## daily challenge (empty in endless)
var best := 0
var left_handed := false

var root: Control
var score_w: ScoreDisplay
var hearts_w: Hearts
var energy_w: EnergyBar
var fever_w: FeverMeter
var combo_w: ComboBadge
var objective_w: ObjectiveBar
var event_w: EventChip
var banners: Banners
var popups: Popups
var split_btn: ActionButton
var squeeze_btn: ActionButton
var pause_btn: ActionButton
var fps_label: Label

var _view := Vector2(Tuning.VIEW_W, Tuning.VIEW_H)
var _safe_top := 0.0
var _safe_bottom := 0.0
var _show := 1.0
var _show_target := 1.0
var _last_hp := -1
var _last_combo := 0
var _split_was_ready := false
var _fps_t := 0.0
var _fps_last := -1
var _dash_charge := 0.0
var _dash_cd := 0.0


func _init() -> void:
	layer = 10
	root = Control.new()
	root.name = "HudRoot"
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	score_w = ScoreDisplay.new()
	hearts_w = Hearts.new()
	energy_w = EnergyBar.new()
	fever_w = FeverMeter.new()
	combo_w = ComboBadge.new()
	objective_w = ObjectiveBar.new()
	event_w = EventChip.new()
	split_btn = ActionButton.new()
	split_btn.setup("split", "split", "SPLIT", Art.C_GRAPE, 72.0)
	squeeze_btn = ActionButton.new()
	squeeze_btn.setup("squeeze", "squeeze", "SQUEEZE", Art.C_MINT, 60.0)
	pause_btn = ActionButton.new()
	pause_btn.setup("pause", "pause", "", Color("fff3f8"), 50.0)
	pause_btn.icon_col = Art.C_TEXT
	banners = Banners.new()
	popups = Popups.new()
	popups.hud = self
	for w in [banners, score_w, hearts_w, energy_w, fever_w, combo_w, objective_w, event_w, split_btn, squeeze_btn,
			pause_btn, popups]:
		(w as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(w)
	fps_label = Art.make_label("", 22, Color(1, 1, 1, 0.85), 5, Color(0.2, 0.05, 0.18, 0.6))
	fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	root.add_child(fps_label)


func setup(p_run: RefCounted, p_player: Node, p_daily: Dictionary, p_best: int) -> void:
	run = p_run
	player = p_player
	daily = p_daily
	best = p_best
	left_handed = bool(Save.get_setting("left_handed", false))
	fps_label.visible = bool(Save.get_setting("show_fps", false))
	objective_w.visible = not daily.is_empty()
	if not daily.is_empty():
		objective_w.desc = str(daily.get("desc", ""))
		if objective_w.desc == "":
			objective_w.desc = "%s %s" % [str(daily.get("objective", "score")).capitalize(), Art.thousands(int(daily.get("target", 0)))]
	if not Save.settings_changed.is_connected(_on_setting):
		Save.settings_changed.connect(_on_setting)
	_last_hp = int(run.hp)
	hearts_w.set_hp(int(run.hp), int(run.max_hp), true)
	score_w.best = best
	layout(get_viewport().get_visible_rect().size if is_inside_tree() else _view)


func _ready() -> void:
	layout(get_viewport().get_visible_rect().size)
	get_viewport().size_changed.connect(func() -> void: layout(get_viewport().get_visible_rect().size))


func _on_setting(key: String, value: Variant) -> void:
	match key:
		"left_handed":
			left_handed = bool(value)
			layout(_view)
		"show_fps":
			fps_label.visible = bool(value)


func layout(view: Vector2) -> void:
	_view = view
	_safe_top = 0.0
	_safe_bottom = 0.0
	if OS.has_feature("mobile"):
		var ws := DisplayServer.window_get_size()
		var sa := DisplayServer.get_display_safe_area()
		if ws.y > 0:
			var k := view.y / float(ws.y)
			_safe_top = maxf(0.0, float(sa.position.y) * k)
			_safe_bottom = maxf(0.0, float(ws.y - sa.end.y) * k)
	var y0 := _safe_top + 16.0
	hearts_w.position = Vector2(20, y0)
	hearts_w.size = Vector2(190, 56)
	energy_w.position = Vector2(26, y0 + 66)
	energy_w.size = Vector2(226, 40)
	fever_w.position = Vector2(26, y0 + 112)
	fever_w.size = Vector2(226, 40)
	score_w.position = Vector2(view.x * 0.5 - 160, y0)
	score_w.size = Vector2(320, 156)
	score_w.pivot_offset = Vector2(160, 46)
	pause_btn.center = Vector2(view.x - 72, y0 + 54)
	combo_w.position = Vector2(view.x * 0.5 - 130, y0 + 158)
	combo_w.base_x = combo_w.position.x
	combo_w.size = Vector2(260, 84)
	combo_w.pivot_offset = Vector2(130, 30)
	objective_w.position = Vector2(view.x * 0.5 - 200, y0 + 246)
	objective_w.size = Vector2(400, 52)
	event_w.position = Vector2(view.x * 0.5 - 170, y0 + (306.0 if objective_w.visible else 246.0))
	event_w.size = Vector2(340, 58)
	_set_notify_top(16.0 + (306.0 if objective_w.visible else 246.0))
	var bx := 112.0 if left_handed else view.x - 112.0
	var by := view.y - _safe_bottom - 128.0
	split_btn.center = Vector2(bx, by)
	squeeze_btn.center = Vector2(bx, by - 176.0)
	banners.position = Vector2.ZERO
	banners.size = view
	popups.position = Vector2.ZERO
	popups.size = view
	popups.target = score_w.position + Vector2(160, 46)
	fps_label.position = Vector2(view.x - 140.0 if left_handed else 20.0, view.y - _safe_bottom - 44.0)
	fps_label.size = Vector2(120, 30)
	for bt in [split_btn, squeeze_btn, pause_btn]:
		(bt as ActionButton).relayout()


## Which HUD button (if any) is under a viewport position: "pause" | "split" | "squeeze" | "".
func button_at(pos: Vector2) -> String:
	if _show < 0.5 or not visible:
		return ""
	for bt in [pause_btn, split_btn, squeeze_btn]:
		var b := bt as ActionButton
		if b.visible and b.hit(pos):
			return b.id
	return ""


func set_button_held(id: String, on: bool) -> void:
	for bt in [pause_btn, split_btn, squeeze_btn]:
		var b := bt as ActionButton
		if b.id == id:
			b.set_held(on)


## Fade the whole HUD in/out (results screen).
func set_shown(on: bool) -> void:
	_show_target = 1.0 if on else 0.0


func _process(delta: float) -> void:
	var rdt := delta / maxf(Engine.time_scale, 0.01)
	if _show != _show_target:
		_show = move_toward(_show, _show_target, rdt * 4.0)
		root.modulate.a = _show
		root.visible = _show > 0.01
	if run == null:
		return
	# score
	var sc: int = run.score()
	score_w.target = sc
	if sc > best:
		score_w.best = sc
	score_w.streak_tier = run.streak_tier()
	score_w.streak_mult = run.streak_mult()
	# hearts
	if int(run.hp) != _last_hp:
		hearts_w.set_hp(int(run.hp), int(run.max_hp), false)
		_last_hp = int(run.hp)
	# energy
	energy_w.value = float(run.energy)
	energy_w.threshold = float(run.split_cost)
	# fever
	fever_w.value01 = clampf(float(run.fever) / Tuning.FEVER_MAX, 0.0, 1.0)
	fever_w.active = run.fever_active()
	# combo
	combo_w.combo = int(run.combo)
	combo_w.mult = float(run.multiplier())
	combo_w.timer01 = clampf(float(run.combo_timer) / Tuning.COMBO_WINDOW, 0.0, 1.0)
	combo_w.multi01 = clampf(float(run.multi_timer) / Tuning.MULTI_DURATION, 0.0, 1.0)
	if int(run.combo) > _last_combo:
		combo_w.pulse()
	_last_combo = int(run.combo)
	# objective
	if objective_w.visible:
		var tgt := maxi(1, int(daily.get("target", 1)))
		var v: int = run.objective_value(str(daily.get("objective", "score")))
		objective_w.value = v
		objective_w.target = tgt
	# split button
	var can_go: bool = run.can_split() and player != null and player.can_split()
	if player != null and player.is_split():
		split_btn.label = "MERGE"
		split_btn.ring = clampf(float(player.split_left) / Tuning.SPLIT_DURATION, 0.0, 1.0)
		split_btn.ring_col = Art.C_PINK
		split_btn.cooldown = 0.0
		split_btn.is_ready = true
		split_btn.dim = false
	else:
		split_btn.label = "SPLIT"
		split_btn.ring = clampf(float(run.energy) / maxf(float(run.split_cost), 1.0), 0.0, 1.0)
		split_btn.ring_col = Art.C_LEMON
		split_btn.cooldown = clampf(float(player.cooldown) / Tuning.SPLIT_COOLDOWN, 0.0, 1.0) if player != null else 0.0
		split_btn.is_ready = can_go
		split_btn.dim = not can_go
		if can_go and not _split_was_ready:
			split_btn.flash()
	_split_was_ready = can_go and not (player != null and player.is_split())
	# squeeze button: squeeze state + dash charge ring + dash cooldown sweep
	squeeze_btn.is_ready = (player != null and bool(player.squeezing)) or _dash_charge >= 1.0
	squeeze_btn.charge = _dash_charge
	squeeze_btn.cooldown = _dash_cd
	squeeze_btn.label = "DASH!" if _dash_charge >= 1.0 else "SQUEEZE"
	if fps_label.visible:
		_fps_t -= rdt
		if _fps_t <= 0.0:
			_fps_t = 0.5
			var f := int(Engine.get_frames_per_second())
			if f != _fps_last:
				_fps_last = f
				fps_label.text = "%d FPS  q%d" % [f, Tuning.quality]


# ------------------------------------------------------------------ event hooks (called by the game)

func pop_score() -> void:
	score_w.pop(0.18)


func flash_heart_gain() -> void:
	hearts_w.set_hp(int(run.hp), int(run.max_hp), false)
	_last_hp = int(run.hp)


func energy_gain(amount: float) -> void:
	energy_w.splash(amount)


func combo_lost(value: int) -> void:
	combo_w.lost(value)


func banner(text: String, sub: String = "", color: Color = Art.C_LEMON, kind: String = "milestone") -> void:
	banners.add(text, sub, color, kind, _view, _safe_top)


func hint(text: String, icon: String, color: Color = Art.C_PINK) -> void:
	banners.add_hint(text, icon, color, _view)


func clear_banners() -> void:
	banners.clear()
	popups.clear()


func new_best_flash() -> void:
	score_w.new_best()


## "CLOSE!" / "PERFECT!" style popup at a screen position; its points text then flies into the score counter.
func popup(pos: Vector2, title: String, points: String, color: Color) -> void:
	popups.add(pos, title, points, color)


## Dash charge (0..1, 1 = ready to launch on release) and dash cooldown (0..1 remaining) for the SQUEEZE button.
func set_dash(charge01: float, cooldown01: float) -> void:
	_dash_charge = clampf(charge01, 0.0, 1.0)
	_dash_cd = clampf(cooldown01, 0.0, 1.0)


func dash_ready_flash() -> void:
	squeeze_btn.flash()


func streak_up(tier: int, mult: float) -> void:
	score_w.streak_pop()
	var names := ["", "HOT STREAK", "ON FIRE", "UNSTOPPABLE", "LEGENDARY"]
	banners.add(names[clampi(tier, 0, 4)], "Score x%s" % _mult_text(mult), Art.C_CORAL, "streak", _view, _safe_top)


func zone_banner(zone_number: int, zone_name: String, color: Color, coins: int) -> void:
	banners.add("ZONE %d" % zone_number, zone_name, color, "zone", _view, _safe_top, "+%d" % coins)


## Run event warning: big title + countdown (seconds) before the event starts.
func event_announce(title: String, sub: String, color: Color, seconds: float) -> void:
	banners.add(title, sub, color, "event", _view, _safe_top, "", seconds)


func event_active(title: String, color: Color, duration: float) -> void:
	event_w.start(title, color, duration)


func event_end() -> void:
	event_w.stop()


static func _mult_text(m: float) -> String:
	return str(int(m)) if is_equal_approx(m, floorf(m)) else "%.1f" % m


# ====================================================================== widgets

## Base: draws through a batching Pen; subclasses implement _paint() and call queue_redraw() only on change.
class Widget extends Control:
	var pen: RefCounted = Pen.new()

	func _draw() -> void:
		pen.begin(self)
		_paint(pen)
		pen.end()

	func _paint(_p: Object) -> void:
		pass

	static func rd(delta: float) -> float:
		return delta / maxf(Engine.time_scale, 0.01)


class ScoreDisplay extends Widget:
	var target := 0
	var shown := 0.0
	var best := 0
	var streak_tier := 0
	var streak_mult := 1.0
	var _scale := 1.0
	var _sv := 0.0
	var _t := 0.0
	var _nb := 0.0          ## "new best" glow timer
	var _last_int := -1
	var _last_best := -1
	var _last_tier := -1
	var _txt := "0"
	var _best_txt := ""
	var show_best := true   ## false in adventure (no endless best there)
	var _streak_txt := ""
	var _spop := 0.0

	func pop(amount: float) -> void:
		_sv += amount * 18.0

	func new_best() -> void:
		_nb = 2.2
		_sv += 4.0

	func streak_pop() -> void:
		_spop = 1.0
		_sv += 2.0

	func _process(delta: float) -> void:
		var rdt := rd(delta)
		_t += rdt
		var dirty := false
		if _nb > 0.0:
			_nb = maxf(0.0, _nb - rdt)
			dirty = true
		if _spop > 0.0:
			_spop = maxf(0.0, _spop - rdt * 2.0)
			dirty = true
		var diff := float(target) - shown
		if diff > 0.0:
			shown = minf(float(target), shown + maxf(diff * (1.0 - exp(-rdt * 9.0)), 30.0 * rdt))
		else:
			shown = float(target)
		var si := int(shown)
		if si != _last_int:
			if _last_int >= 0 and si / 100 != _last_int / 100 and si - _last_int >= 10:
				_sv += 1.1
			_last_int = si
			_txt = Art.thousands(si)
			dirty = true
		if best != _last_best:
			_last_best = best
			_best_txt = "BEST " + Art.thousands(best)
			dirty = true
		if streak_tier != _last_tier:
			_last_tier = streak_tier
			_streak_txt = "STREAK x" + ("%d" % int(streak_mult) if is_equal_approx(streak_mult, floorf(streak_mult)) else "%.1f" % streak_mult)
			dirty = true
		if absf(_sv) > 0.001 or absf(_scale - 1.0) > 0.001:
			_sv += (-(_scale - 1.0) * 380.0 - _sv * 16.0) * rdt
			_scale += _sv * rdt
			var s := clampf(_scale, 0.7, 1.5)
			scale = Vector2(s, s)
		if dirty:
			queue_redraw()

	func _paint(p: Object) -> void:
		var by := 100.0
		var bw := Art.text_width(_best_txt, 24, 700)
		if show_best:
			Art.icon(p, "trophy", Vector2(size.x * 0.5 - bw * 0.5 - 16.0, by), 26.0, Art.C_LEMON)
		var tier_cols := [Art.C_SKY, Color("ffb020"), Art.C_CORAL, Art.C_PINK, Art.C_GRAPE]
		var sc := Vector2(size.x * 0.5, 136.0)
		var sw := 0.0
		if streak_tier > 0:
			sw = Art.text_width(_streak_txt, 22, 700) + 56.0
			var k := 1.0 + 0.25 * sin(_spop * PI)
			var r := Rect2(sc - Vector2(sw * 0.5, 17) * k, Vector2(sw, 34) * k)
			var col: Color = tier_cols[clampi(streak_tier, 0, 4)]
			Art.glossy_rrect(p, r, 17.0 * k, col, col.darkened(0.45), 0.6, 0.6)
			Art.icon(p, "flame", Vector2(r.position.x + 20.0 * k, sc.y), 22.0 * k, Color.WHITE)
		var col_txt := Color.WHITE
		if _nb > 0.0:
			col_txt = Color.WHITE.lerp(Art.C_LEMON, 0.5 + 0.5 * sin(_t * 14.0))
		Art.text(p, Vector2(size.x * 0.5, 46.0), _txt, 70, col_txt, 14, Color(0.29, 0.1, 0.27, 0.95), 700, 1.0)
		if show_best:
			Art.text(p, Vector2(size.x * 0.5 + 12.0, by), _best_txt, 24, Color(1, 1, 1, 0.95), 8, Color(0.29, 0.1, 0.27, 0.85), 700)
		if streak_tier > 0:
			Art.text(p, sc + Vector2(12, 0), _streak_txt, 22, Color.WHITE, 5, Color(0.25, 0.06, 0.2, 0.7), 700)


class Hearts extends Widget:
	var hp := 3
	var max_hp := 3
	var _pop: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0]
	var _lost: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0]
	var _t := 0.0

	func set_hp(p_hp: int, p_max: int, instant: bool) -> void:
		var old := hp
		hp = p_hp
		max_hp = mini(p_max, 5)
		queue_redraw()
		if instant:
			return
		for i in max_hp:
			if i < hp and i >= old:
				_pop[i] = 1.0
			elif i >= hp and i < old:
				_lost[i] = 1.0

	func _process(delta: float) -> void:
		var rdt := rd(delta)
		_t += rdt
		var anim := hp == 1 and max_hp > 1
		for i in 5:
			if _pop[i] > 0.0 or _lost[i] > 0.0:
				anim = true
				_pop[i] = maxf(0.0, _pop[i] - rdt * 2.2)
				_lost[i] = maxf(0.0, _lost[i] - rdt * 1.6)
		if anim:
			queue_redraw()

	func _paint(p: Object) -> void:
		for i in max_hp:
			var c := Vector2(30.0 + i * 60.0, 28.0)
			var r := 25.0
			if i < hp:
				var s := 1.0 + 0.45 * sin(_pop[i] * PI) * _pop[i]
				if hp == 1 and max_hp > 1:
					s *= 1.0 + 0.12 * maxf(0.0, sin(_t * 7.5)) ** 4.0
				_full_heart(p, c, r * s)
			else:
				_empty_heart(p, c, r)
				if _lost[i] > 0.0:
					var k := _lost[i]
					var s2 := 1.0 + (1.0 - k) * 0.9
					var col := Color(Art.C_HEART, k * k)
					p.draw_colored_polygon(Art.heart_pts(c, r * s2), Color(col, col.a * 0.55))
					for j in 6:
						var a := TAU * j / 6.0 + 0.4
						p.draw_circle(c + Vector2(cos(a), sin(a)) * (1.0 - k) * 46.0, 5.0 * k, Color(Art.C_HEART.lightened(0.2), k))

	func _full_heart(p: Object, c: Vector2, r: float) -> void:
		p.draw_colored_polygon(Art.heart_pts(c + Vector2(0, 3), r), Color(0.25, 0.04, 0.16, 0.25))
		var pts := Art.heart_pts(c, r)
		Art.vgrad_poly(p, pts, Art.C_HEART.lightened(0.25), Art.C_HEART.darkened(0.12))
		p.draw_polyline(Art.closed(pts), Color("a3123f"), 3.0, true)
		p.draw_colored_polygon(Art.ellipse_pts(c + Vector2(-r * 0.36, -r * 0.3), r * 0.26, r * 0.15, -0.6, 14), Color(1, 1, 1, 0.65))
		p.draw_circle(c + Vector2(r * 0.4, -r * 0.34), r * 0.07, Color(1, 1, 1, 0.7))

	func _empty_heart(p: Object, c: Vector2, r: float) -> void:
		var pts := Art.heart_pts(c, r)
		p.draw_colored_polygon(pts, Color(0.25, 0.06, 0.2, 0.3))
		p.draw_polyline(Art.closed(pts), Color(1, 1, 1, 0.55), 3.0, true)


class EnergyBar extends Widget:
	var value := 20.0
	var threshold := 35.0
	var _shown := 20.0
	var _vel := 0.0
	var _t := 0.0
	var _splash := 0.0
	var _glow := 0.0        ## pulse after the bar crosses the split threshold
	var _was_full := false
	var _bubbles := PackedVector3Array()    ## x01, y01, speed
	var _idle_t := 0.0

	func _init() -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = 42
		for i in 9:
			_bubbles.append(Vector3(rng.randf(), rng.randf(), rng.randf_range(0.25, 0.7)))

	func splash(amount: float) -> void:
		_vel += amount * 6.0
		_splash = minf(1.0, _splash + 0.5)

	func _process(delta: float) -> void:
		var rdt := rd(delta)
		_t += rdt
		var full := value >= threshold
		if full and not _was_full:
			_glow = 1.5
		_was_full = full
		var active := absf(value - _shown) > 0.05 or absf(_vel) > 0.05 or _splash > 0.0 or _glow > 0.0
		_splash = maxf(0.0, _splash - rdt * 2.0)
		_glow = maxf(0.0, _glow - rdt)
		# gooey spring toward the value (overshoots a little)
		_vel += ((value - _shown) * 90.0 - _vel * 11.0) * rdt
		_shown += _vel * rdt
		for i in _bubbles.size():
			var b := _bubbles[i]
			b.x += b.z * rdt * 0.22
			if b.x > 1.0:
				b.x -= 1.0
			_bubbles[i] = b
		# idle: bubbles drift slowly -> a cheap redraw at ~12 Hz is plenty
		_idle_t -= rdt
		if active or _idle_t <= 0.0:
			_idle_t = 0.08
			queue_redraw()

	func _paint(p: Object) -> void:
		var h := size.y - 8.0
		var r := Rect2(Vector2(22, 4), Vector2(size.x - 22.0, h))
		var full := value >= threshold
		var c_top := Color("7ff5ff") if full else Color("ffe46b")
		var c_bot := Color("2fc6e8") if full else Color("ff9d2e")
		var bc := Vector2(20, size.y * 0.5)
		var glow := (0.5 + 0.5 * sin(_t * 6.0)) * minf(_glow, 1.0) if full else 0.0
		if full:
			p.draw_circle(bc, 25.0 + glow * 4.0, Color(c_top, 0.25 + 0.2 * glow))
		# track
		p.draw_colored_polygon(Art.rrect_pts(Rect2(r.position + Vector2(0, 3), r.size), h * 0.5), Color(0.2, 0.04, 0.16, 0.25))
		var track := Art.rrect_pts(r, h * 0.5)
		p.draw_colored_polygon(track, Color(0.24, 0.07, 0.22, 0.55))
		var f01 := clampf(_shown / Tuning.ENERGY_MAX, 0.0, 1.0)
		if f01 > 0.004:
			var fw := maxf(h, r.size.x * f01)
			var pts := _goo_poly(r.position, fw, h, absf(_vel) * 0.03 + _splash * 2.5)
			Art.vgrad_poly(p, pts, c_top, c_bot)
			for b in _bubbles:
				var bx := r.position.x + 8.0 + b.x * (fw - 16.0)
				var by := r.position.y + h * (0.3 + 0.5 * b.y) + sin(_t * 3.0 + b.y * 9.0) * 2.0
				p.draw_circle(Vector2(bx, by), 2.0 + b.z * 3.0, Color(1, 1, 1, 0.35))
			var g := Rect2(r.position + Vector2(h * 0.35, h * 0.14), Vector2(maxf(0.0, fw - h * 0.7), h * 0.26))
			if g.size.x > 4.0:
				p.draw_colored_polygon(Art.rrect_pts(g, g.size.y * 0.5), Color(1, 1, 1, 0.45))
		# split cost marker
		var mx := r.position.x + r.size.x * clampf(threshold / Tuning.ENERGY_MAX, 0.0, 1.0)
		p.draw_line(Vector2(mx, r.position.y + 3), Vector2(mx, r.end.y - 3), Color(1, 1, 1, 0.85), 3.0, true)
		p.draw_colored_polygon(PackedVector2Array([Vector2(mx - 6, r.position.y - 4), Vector2(mx + 6, r.position.y - 4), Vector2(mx, r.position.y + 4)]), Color(1, 1, 1, 0.95))
		p.draw_polyline(Art.closed(track), Color(1, 1, 1, 0.85), 3.0, true)
		Art.glossy_disc(p, bc, 21.0, Color("ffcf3a") if not full else Color("4fd8f0"), 0.8)
		Art.icon(p, "bolt", bc, 26.0, Color.WHITE)

	func _goo_poly(p0: Vector2, fw: float, h: float, amp: float) -> PackedVector2Array:
		var pts := PackedVector2Array()
		var rad := h * 0.5
		var cl := p0 + Vector2(rad, rad)
		for i in 9:
			var a := PI * 0.5 + PI * float(i) / 8.0
			pts.append(cl + Vector2(cos(a), sin(a)) * rad)
		amp = minf(amp, 5.0) + 1.2
		var seg := maxi(2, int((fw - h) / 14.0))
		for i in seg + 1:
			var x := p0.x + rad + (fw - h) * float(i) / float(seg)
			var wv := sin(x * 0.09 - _t * 7.0) * amp * 0.5 + sin(x * 0.21 + _t * 4.0) * amp * 0.25
			pts.append(Vector2(x, p0.y + wv * 0.6))
		var cr := p0 + Vector2(fw - rad, rad)
		var bulge := 1.0 + minf(amp, 6.0) * 0.03
		for i in 9:
			var a := -PI * 0.5 + PI * float(i) / 8.0
			pts.append(cr + Vector2(cos(a) * bulge, sin(a)) * rad)
		return pts


## Fever meter: fills from droplets / near misses / perfects / smashes; drains with shimmering stripes while
## fever mode runs.
class FeverMeter extends Widget:
	var value01 := 0.0
	var active := false
	var _shown := 0.0
	var _t := 0.0
	var _last_q := -1
	var _was_active := false
	var _pop := 0.0

	func _process(delta: float) -> void:
		var rdt := rd(delta)
		_t += rdt
		var before := _shown
		_shown = lerpf(_shown, value01, 1.0 - exp(-rdt * (14.0 if active else 8.0)))
		if absf(_shown - value01) < 0.002:
			_shown = value01
		if _shown > before + 0.004 and not active:
			_pop = minf(1.0, _pop + 0.35)
		_pop = maxf(0.0, _pop - rdt * 3.0)
		var q := int(_shown * 160.0)
		if active or active != _was_active or q != _last_q or _pop > 0.0:
			_last_q = q
			queue_redraw()
		_was_active = active
		var s := 1.0 + 0.06 * sin(_pop * PI)
		if absf(scale.x - s) > 0.001:
			pivot_offset = size * 0.5
			scale = Vector2(s, s)

	func _paint(p: Object) -> void:
		var h := size.y - 10.0
		var r := Rect2(Vector2(22, 5), Vector2(size.x - 22.0, h))
		p.draw_colored_polygon(Art.rrect_pts(Rect2(r.position + Vector2(0, 3), r.size), h * 0.5), Color(0.2, 0.04, 0.16, 0.25))
		var track := Art.rrect_pts(r, h * 0.5)
		p.draw_colored_polygon(track, Color(0.24, 0.07, 0.22, 0.55))
		if _shown > 0.004:
			var fw := maxf(h, r.size.x * _shown)
			var fr := Rect2(r.position, Vector2(fw, h))
			var top := Color("fff0a0") if not active else Color("fff6c8")
			var bot := Color("ff9a1f") if not active else Color("ff5c8a").lerp(Color("ffb020"), 0.5 + 0.5 * sin(_t * 8.0))
			Art.vgrad_poly(p, Art.rrect_pts(fr, h * 0.5), top, bot)
			if active:
				# diagonal shimmer stripes
				var x := fr.position.x + fmod(_t * 160.0, 28.0) - 28.0
				while x < fr.end.x:
					var x0 := maxf(x, fr.position.x + 6.0)
					var x1 := minf(x + 12.0, fr.end.x - 6.0)
					if x1 > x0 + 1.0:
						p.draw_colored_polygon(PackedVector2Array([Vector2(x0 + 6, fr.position.y + 3), Vector2(x1 + 6, fr.position.y + 3),
							Vector2(x1, fr.end.y - 3), Vector2(x0, fr.end.y - 3)]), Color(1, 1, 1, 0.28))
					x += 28.0
			var g := Rect2(fr.position + Vector2(h * 0.35, h * 0.14), Vector2(maxf(0.0, fw - h * 0.7), h * 0.26))
			if g.size.x > 4.0:
				p.draw_colored_polygon(Art.rrect_pts(g, g.size.y * 0.5), Color(1, 1, 1, 0.4))
		p.draw_polyline(Art.closed(track), Color(1, 1, 1, 0.85), 3.0, true)
		var bc := Vector2(20, size.y * 0.5)
		var full := active or _shown >= 0.999
		if full:
			p.draw_circle(bc, 25.0 + 3.0 * sin(_t * 9.0), Color(Art.C_GOLD, 0.35))
		Art.glossy_disc(p, bc, 20.0, Art.C_GOLD if full else Color("ff8a3d"), 0.8)
		Art.icon(p, "flame", bc, 24.0, Color.WHITE)
		if active:
			Art.text(p, r.get_center() + Vector2(10, 0), "FEVER!", 22, Color.WHITE, 6, Color("b34a00"), 700)
		elif _shown > 0.0:
			Art.text(p, r.get_center() + Vector2(10, 0), "FEVER", 18, Color(1, 1, 1, 0.9), 5, Color(0.3, 0.08, 0.2, 0.8), 700)


class ComboBadge extends Widget:
	var combo := 0
	var mult := 1.0
	var timer01 := 0.0
	var multi01 := 0.0
	var _scale := 0.0
	var _sv := 0.0
	var _vis := 0.0
	var _t := 0.0
	var _lost_t := 0.0
	var _lost_val := 0
	var _last_combo := -1
	var _last_mult := -1.0
	var _last_multi := -1
	var _bar: TimerBar
	var _ctext := ""
	var _mtext := ""

	func _init() -> void:
		_bar = TimerBar.new()
		_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bar.position = Vector2(130.0 - 75.0, 61.0)
		_bar.size = Vector2(150.0, 7.0)
		add_child(_bar)

	func pulse() -> void:
		_sv += 5.5

	func lost(v: int) -> void:
		if v >= 5:
			_lost_t = 1.0
			_lost_val = v

	func _tier_col() -> Color:
		if mult >= 4.0:
			return Art.C_GRAPE
		if mult >= 3.0:
			return Art.C_PINK
		if mult >= 2.0:
			return Art.C_CORAL
		if mult >= 1.5:
			return Color("ffb020")
		return Art.C_SKY

	func _process(delta: float) -> void:
		var rdt := rd(delta)
		_t += rdt
		var dirty := false
		if _lost_t > 0.0:
			_lost_t = maxf(0.0, _lost_t - rdt * 1.3)
			dirty = true
		var want := 1.0 if combo >= 2 else 0.0
		var was_vis := _vis
		_vis = move_toward(_vis, want, rdt * 6.0)
		if (_vis > 0.01) != (was_vis > 0.01) or (combo >= 2) != (_last_combo >= 2):
			dirty = true
		_sv += ((want - _scale) * 300.0 - _sv * 15.0) * rdt
		_scale += _sv * rdt
		if combo != _last_combo or not is_equal_approx(mult, _last_mult):
			_last_combo = combo
			_last_mult = mult
			_ctext = str(combo)
			_mtext = "x" + _mt(mult)
			dirty = true
		var mq := int(multi01 * 48.0)
		if mq != _last_multi:
			_last_multi = mq
			dirty = true
		# springy pop / wobble / urgency shake animate the node, not the drawing
		var s := clampf(_scale, 0.0, 1.6) if combo >= 2 else 1.0
		scale = Vector2(s, s)
		rotation = sin(_t * 3.0) * 0.03 if combo >= 2 else 0.0
		var shake := sin(_t * 50.0) * 2.0 if (timer01 < 0.3 and combo >= 2) else 0.0
		_bar.scale.x = maxf(timer01, 0.05)
		_bar.visible = timer01 > 0.0 and combo >= 2
		position.x = base_x + shake
		if dirty:
			queue_redraw()

	var base_x := 0.0         ## layout x (the urgency shake offsets around it)

	static func _mt(m: float) -> String:
		return str(int(m)) if is_equal_approx(m, floorf(m)) else "%.1f" % m

	func _paint(p: Object) -> void:
		var c := Vector2(size.x * 0.5, 30.0)
		if _lost_t > 0.0 and combo < 2:
			var k := _lost_t
			Art.text(p, c + Vector2(0, (1.0 - k) * 18.0), "COMBO LOST", 26, Color(1, 1, 1, k * 0.9), 7, Color(0.3, 0.08, 0.25, 0.8), 700)
		if combo < 2:
			return
		var col := _tier_col()
		var w := 190.0
		var r := Rect2(c + Vector2(-w * 0.5, -27), Vector2(w, 54))
		Art.glossy_rrect(p, r, 27.0, col, col.darkened(0.45), 1.0, 1.0)
		var tb := Rect2(c + Vector2(-w * 0.5 + 20, 31), Vector2((w - 40.0), 7))
		p.draw_colored_polygon(Art.rrect_pts(tb, 3.5), Color(0.2, 0.05, 0.18, 0.35))
		if multi01 > 0.0:
			var mc := c + Vector2(w * 0.5 + 36.0, 0)
			p.draw_circle(mc, 27.0, Color(0.2, 0.05, 0.18, 0.3))
			Art.glossy_disc(p, mc, 24.0, Color("ff5cc8"), 0.0)
			p.draw_arc(mc, 29.0, -PI * 0.5, -PI * 0.5 + TAU * multi01, 32, Color.WHITE, 4.0, true)
		Art.text(p, c + Vector2(-w * 0.5 + 46, 0), _mtext, 36, Color.WHITE, 8, col.darkened(0.5), 700)
		Art.text(p, c + Vector2(32, -9), "COMBO", 17, Color(1, 1, 1, 0.92), 0, Color.BLACK, 700)
		Art.text(p, c + Vector2(32, 12), _ctext, 25, Color.WHITE, 6, col.darkened(0.5), 700)
		if multi01 > 0.0:
			Art.text(p, c + Vector2(w * 0.5 + 36.0, 0), "2x", 22, Color.WHITE, 5, Color("7b1d5e"), 700)


## Combo window timer: drawn once, shrunk with scale.x (no per-frame redraw).
class TimerBar extends Widget:
	func _paint(p: Object) -> void:
		p.draw_colored_polygon(Art.rrect_pts(Rect2(Vector2.ZERO, size), 3.5), Color(1, 1, 1, 0.9))


class ObjectiveBar extends Widget:
	var desc := ""
	var value := 0
	var target := 1
	var _shown := 0.0
	var _done_t := 0.0
	var _was_done := false
	var _last_q := -1
	var _txt := ""

	func _process(delta: float) -> void:
		var rdt := rd(delta)
		var f := clampf(float(value) / float(maxi(target, 1)), 0.0, 1.0)
		_shown = lerpf(_shown, f, 1.0 - exp(-rdt * 6.0))
		var done := value >= target
		if done and not _was_done:
			_done_t = 1.0
		_was_done = done
		var q := int(_shown * 200.0) * 100000 + mini(value, target)
		if q != _last_q or _done_t > 0.0:
			_last_q = q
			_txt = "DAILY GOAL COMPLETE!" if done else "%s  %s/%s" % [desc, Art.thousands(mini(value, target)), Art.thousands(target)]
			queue_redraw()
		_done_t = maxf(0.0, _done_t - rdt)

	func _paint(p: Object) -> void:
		var r := Rect2(Vector2(0, 8), Vector2(size.x, 38))
		p.draw_colored_polygon(Art.rrect_pts(Rect2(r.position + Vector2(0, 3), r.size), 19), Color(0.2, 0.04, 0.16, 0.22))
		p.draw_colored_polygon(Art.rrect_pts(r, 19), Color(1, 1, 1, 0.9))
		var done := value >= target
		var col := Art.C_MINT if done else Color("ffb84d")
		if _shown > 0.004:
			var fr := Rect2(r.position + Vector2(4, 4), Vector2(maxf(30.0, (r.size.x - 8.0) * _shown), r.size.y - 8.0))
			Art.vgrad_poly(p, Art.rrect_pts(fr, 15), col.lightened(0.2), col.darkened(0.05))
		p.draw_polyline(Art.closed(Art.rrect_pts(r, 19)), Color(0.29, 0.1, 0.27, 0.35), 2.0, true)
		if _done_t > 0.0:
			p.draw_polyline(Art.closed(Art.rrect_pts(r.grow(6.0 * (1.0 - _done_t)), 22)), Color(Art.C_MINT, _done_t), 4.0, true)
		Art.icon(p, "check" if done else "target", Vector2(24, r.get_center().y), 24.0, Art.C_TEXT)
		Art.text(p, Vector2(size.x * 0.5 + 12, r.get_center().y), _txt, 20, Art.C_TEXT, 0, Color.BLACK, 700)


## Active run event: name + remaining-time bar.
class EventChip extends Widget:
	var title := ""
	var col := Color.WHITE
	var duration := 1.0
	var left := 0.0
	var _vis := 0.0
	var _on := false
	var _last_q := -1
	var _t := 0.0

	func start(p_title: String, p_col: Color, p_dur: float) -> void:
		title = p_title
		col = p_col
		duration = maxf(p_dur, 0.1)
		left = duration
		_on = true
		_last_q = -1

	func stop() -> void:
		_on = false

	func _process(delta: float) -> void:
		var rdt := rd(delta)
		_t += rdt
		if _on:
			left = maxf(0.0, left - delta)
		var was := _vis
		_vis = move_toward(_vis, 1.0 if _on else 0.0, rdt * 5.0)
		modulate.a = _vis
		visible = _vis > 0.01
		if not visible:
			return
		pivot_offset = size * 0.5
		var s := 0.8 + 0.2 * _vis + (0.04 * sin(_t * 8.0) if left < 2.0 and _on else 0.0)
		scale = Vector2(s, s)
		var q := int(left / duration * 96.0)
		if q != _last_q or (was <= 0.01):
			_last_q = q
			queue_redraw()

	func _paint(p: Object) -> void:
		var r := Rect2(Vector2(0, 4), Vector2(size.x, size.y - 8.0))
		Art.glossy_rrect(p, r, r.size.y * 0.5, col, col.darkened(0.45), 0.8, 0.8)
		var tb := Rect2(r.position + Vector2(64, r.size.y - 14), Vector2(r.size.x - 90, 7))
		p.draw_colored_polygon(Art.rrect_pts(tb, 3.5), Color(0.15, 0.04, 0.14, 0.35))
		var f := clampf(left / duration, 0.0, 1.0)
		if f > 0.0:
			p.draw_colored_polygon(Art.rrect_pts(Rect2(tb.position, Vector2(maxf(7.0, tb.size.x * f), 7)), 3.5), Color.WHITE)
		Art.glossy_disc(p, Vector2(r.position.x + 30, r.get_center().y), 20.0, Color.WHITE, 0.0)
		Art.icon(p, "bolt", Vector2(r.position.x + 30, r.get_center().y), 24.0, col.darkened(0.2))
		Art.text(p, Vector2(r.position.x + 64 + (r.size.x - 90) * 0.5, r.position.y + 18), title, 24, Color.WHITE, 6, col.darkened(0.55), 700)


class ActionButton extends Widget:
	var id := ""
	var icon_name := ""
	var label := ""
	var base_col := Color.WHITE
	var icon_col := Color.WHITE
	var radius := 60.0
	var center := Vector2.ZERO
	var ring := -1.0          ## -1 = no ring, else 0..1 progress
	var ring_col := Color.WHITE
	var cooldown := 0.0       ## 0..1 remaining cooldown sweep
	var charge := 0.0         ## 0..1 dash charge ring (squeeze button)
	var is_ready := false     ## glow / active state
	var dim := false
	var _held := false
	var _scale := 1.0
	var _sv := 0.0
	var _t := 0.0
	var _flash := 0.0
	var _sig := -1
	var _sig_label := ""
	var _sig_col := Color.WHITE
	var _halo: Halo

	func setup(p_id: String, p_icon: String, p_label: String, p_col: Color, p_radius: float) -> void:
		id = p_id
		icon_name = p_icon
		label = p_label
		base_col = p_col
		radius = p_radius
		if p_id == "split":
			ring = 0.0
		_halo = Halo.new()
		_halo.show_behind_parent = true
		_halo.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_halo)

	func relayout() -> void:
		var e := radius + 40.0
		position = center - Vector2(e, e)
		size = Vector2(e, e) * 2.0
		pivot_offset = size * 0.5
		_halo.position = Vector2.ZERO
		_halo.size = size
		_halo.pivot_offset = size * 0.5
		_halo.radius = radius + 12.0
		_sig = -1

	## Generous touch target (>= 124 px even for the pause button).
	func hit(p: Vector2) -> bool:
		return p.distance_to(center) <= maxf(radius + 14.0, 62.0)

	func set_held(on: bool) -> void:
		if on and not _held:
			_sv -= 4.0
		elif not on and _held:
			_sv += 3.0
		_held = on
		_sig = -1

	func flash() -> void:
		_flash = 1.0
		_sv += 3.5

	func _process(delta: float) -> void:
		var rdt := rd(delta)
		_t += rdt
		var flashing := _flash > 0.0
		_flash = maxf(0.0, _flash - rdt * 2.0)
		var tgt := 0.88 if _held else 1.0
		if absf(_sv) > 0.001 or absf(_scale - tgt) > 0.001:
			_sv += ((tgt - _scale) * 420.0 - _sv * 18.0) * rdt
			_scale += _sv * rdt
			var s := clampf(_scale, 0.6, 1.3)
			scale = Vector2(s, s)
		# halo pulse animates modulate/scale only
		var charged := charge >= 1.0
		var halo_on := (is_ready and not dim and id != "pause") or charged
		_halo.visible = halo_on
		if halo_on:
			var sp := 9.0 if charged else 5.0
			var p := 0.5 + 0.5 * sin(_t * sp)
			_halo.modulate.a = 0.55 + 0.45 * p
			var hs := 1.0 + 0.06 * p
			_halo.scale = Vector2(hs, hs)
			var hc := Art.C_GOLD if charged else base_col.lightened(0.15)
			if _halo.col != hc:
				_halo.col = hc
				_halo.queue_redraw()
		var rq := (int(ring * 96.0) + 1) if ring >= 0.0 else 0
		var sig := int(dim) | (int(_held) << 1) | (int(is_ready) << 2) | (rq << 3) | (int(cooldown * 64.0) << 11) \
			| (int(charge * 64.0) << 18)
		if sig != _sig or flashing or label != _sig_label or ring_col != _sig_col:
			_sig = sig
			_sig_label = label
			_sig_col = ring_col
			queue_redraw()

	func _paint(p: Object) -> void:
		var c := size * 0.5
		var r := radius
		var col := base_col
		if dim:
			col = base_col.lerp(Color("b9a7c2"), 0.65)
		if _held:
			col = col.darkened(0.12)
		if _flash > 0.0:
			p.draw_arc(c, r + 8.0 + (1.0 - _flash) * 26.0, 0, TAU, 48, Color(1, 1, 1, _flash), 6.0 * _flash + 1.0, true)
		Art.glossy_disc(p, c, r, col, 1.0)
		if cooldown > 0.0:
			var pts := PackedVector2Array([c])
			var n := 32
			for i in n + 1:
				var a := -PI * 0.5 + TAU * cooldown * float(i) / float(n)
				pts.append(c + Vector2(cos(a), sin(a)) * (r - 2.0))
			if pts.size() >= 3:
				p.draw_colored_polygon(pts, Color(0.18, 0.05, 0.2, 0.4))
		var iy := -r * 0.12 if label != "" else 0.0
		Art.icon(p, icon_name, c + Vector2(0, iy + 2.0), r * 0.82, Color(0.2, 0.05, 0.18, 0.25))
		Art.icon(p, icon_name, c + Vector2(0, iy), r * 0.82, icon_col)
		# energy / time ring
		if ring >= 0.0:
			p.draw_arc(c, r + 8.0, 0, TAU, 64, Color(0.2, 0.05, 0.18, 0.4), 9.0, true)
			if ring > 0.0:
				p.draw_arc(c, r + 8.0, -PI * 0.5, -PI * 0.5 + TAU * ring, maxi(8, int(64 * ring)), ring_col, 7.0, true)
				var ea := -PI * 0.5 + TAU * ring
				p.draw_circle(c + Vector2(cos(ea), sin(ea)) * (r + 8.0), 4.5, Color.WHITE)
		# dash charge ring
		if charge > 0.0:
			var cc := Art.C_GOLD if charge >= 1.0 else Art.C_CORAL.lerp(Art.C_GOLD, charge)
			p.draw_arc(c, r + 9.0, 0, TAU, 64, Color(0.2, 0.05, 0.18, 0.4), 10.0, true)
			p.draw_arc(c, r + 9.0, -PI * 0.5, -PI * 0.5 + TAU * charge, maxi(8, int(64 * charge)), cc, 8.0, true)
		if label != "":
			var lc := col.darkened(0.45)
			if charge >= 1.0:
				lc = Color("b36b00")
			Art.text(p, c + Vector2(0, r * 0.5), label, int(r * 0.27), Color.WHITE, 5, lc, 700)


## Soft disc behind a button; pulsed through modulate/scale by the button.
class Halo extends Widget:
	var radius := 70.0
	var col := Color.WHITE

	func _paint(p: Object) -> void:
		var c := size * 0.5
		p.draw_circle(c, radius + 4.0, Color(col, 0.18))
		p.draw_circle(c, radius, Color(col, 0.32))


class Banners extends Widget:
	## {text, sub, col, kind, t, life, pos, icon, extra, count}
	const CENTER := ["milestone", "combo", "best", "warn", "zone", "fever", "event"]
	var _items: Array = []
	var _queue: Array = []
	var _t := 0.0
	var _had := false

	func add(text: String, sub: String, col: Color, kind: String, view: Vector2, safe_top: float, extra: String = "",
			count: float = 0.0) -> void:
		var y := view.y * 0.3
		var life := 1.5
		match kind:
			"new":
				y = safe_top + 330.0
				life = 2.2
			"combo":
				y = view.y * 0.34
				life = 1.4
			"warn":
				y = view.y * 0.4
				life = 1.8
			"best":
				y = view.y * 0.3
				life = 1.8
			"zone":
				y = view.y * 0.3
				life = 2.4
			"fever":
				y = view.y * 0.36
				life = 1.6
			"event":
				y = view.y * 0.32
				life = maxf(count, 1.0) + 0.5
			"streak":
				y = safe_top + 262.0   # below the score's streak pill (ends ~y 153)
				life = 1.6
		var item := {"text": text, "sub": sub, "col": col, "kind": kind, "t": 0.0, "life": life,
			"pos": Vector2(view.x * 0.5, y), "icon": "", "extra": extra, "count": count}
		if CENTER.has(kind):
			for q in _queue:
				if q.kind == kind:
					_queue.erase(q)
					break
			var cur := _center_active()
			if not cur.is_empty():
				# events, zones and fever jump the queue (they're time-critical)
				var urgent := kind == "event" or kind == "fever" or kind == "zone"
				cur.life = minf(float(cur.life), float(cur.t) + (0.12 if urgent else 0.25))
				if urgent:
					_queue.push_front(item)
				else:
					_queue.append(item)
				_had = true
				return
		else:
			for it in _items:
				if it.kind == kind:
					_items.erase(it)
					break
		_items.append(item)
		_had = true

	func add_hint(text: String, icon: String, col: Color, view: Vector2) -> void:
		for it in _items:
			if it.kind == "hint":
				_items.erase(it)
				break
		_items.append({"text": text, "sub": "", "col": col, "kind": "hint", "t": 0.0, "life": 3.4,
			"pos": Vector2(view.x * 0.5, view.y * 0.5), "icon": icon, "extra": "", "count": 0.0})
		_had = true

	func _center_active() -> Dictionary:
		for it in _items:
			if CENTER.has(it.kind):
				return it
		return {}

	func active_count() -> int:
		return _items.size() + _queue.size()

	func has_kind(kind: String) -> bool:
		for it in _items:
			if it.kind == kind:
				return true
		for it in _queue:
			if it.kind == kind:
				return true
		return false

	func clear() -> void:
		_items.clear()
		_queue.clear()

	func _process(delta: float) -> void:
		var rdt := rd(delta)
		_t += rdt
		var i := _items.size() - 1
		while i >= 0:
			var it: Dictionary = _items[i]
			it.t = float(it.t) + rdt
			if float(it.t) >= float(it.life):
				_items.remove_at(i)
			i -= 1
		if not _queue.is_empty() and _center_active().is_empty():
			_items.append(_queue.pop_front())
		if not _items.is_empty():
			queue_redraw()
			_had = true
		elif _had:
			_had = false
			queue_redraw()

	func _paint(p: Object) -> void:
		for it in _items:
			var t: float = it.t
			var life: float = it.life
			var a := clampf((life - t) / 0.25, 0.0, 1.0)
			var k := clampf(t / 0.45, 0.0, 1.0)
			var s := 1.0 + sin(k * PI * 2.5) * (1.0 - k) * 0.45
			if t < 0.08:
				s = t / 0.08 * 1.2
			var col: Color = it.col
			var pos: Vector2 = it.pos
			match str(it.kind):
				"hint":
					_draw_hint(p, it, pos, s, a)
				"new":
					_draw_new(p, it, pos, s, a)
				"zone":
					_draw_zone(p, it, pos, s, a)
				"event":
					_draw_event(p, it, pos, s, a)
				"streak":
					_draw_streak(p, it, pos, s, a)
				_:
					pos.y -= t * 22.0
					p.draw_set_transform(pos, sin(t * 2.0) * 0.03, Vector2(s, s))
					if it.kind == "combo" or it.kind == "best" or it.kind == "fever":
						var rays := 16 if it.kind == "fever" else 12
						for j in rays:
							var ang := TAU * j / float(rays) + _t * 0.6
							var r0 := 64.0 + 10.0 * sin(_t * 6.0 + j)
							p.draw_line(Vector2(cos(ang), sin(ang)) * r0, Vector2(cos(ang), sin(ang)) * (r0 + 40.0), Color(col.lightened(0.4), 0.4 * a), 7.0, true)
					Art.title(p, Vector2.ZERO, it.text, 80 if it.kind == "fever" else 68, col, a)
					if str(it.sub) != "":
						Art.text(p, Vector2(0, 56), it.sub, 28, Color(1, 1, 1, a), 8, Color(col.darkened(0.55), a), 700)
					p.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	func _draw_new(p: Object, it: Dictionary, pos: Vector2, s: float, a: float) -> void:
		p.draw_set_transform(pos, -0.04, Vector2(s, s))
		var tw := Art.text_width(it.sub, 34, 700)
		var w := tw + 150.0
		var r := Rect2(Vector2(-w * 0.5, -34), Vector2(w, 68))
		Art.glossy_rrect(p, r, 34.0, Color(Color.WHITE, a), Color(0.29, 0.1, 0.27, 0.35 * a), a, a)
		var tag := Rect2(Vector2(-w * 0.5 - 14, -26), Vector2(108, 52))
		Art.glossy_rrect(p, tag, 22.0, Color(it.col, a), Color(it.col.darkened(0.4), a), 0.0, a)
		Art.text(p, tag.get_center(), "NEW!", 30, Color(1, 1, 1, a), 6, Color(it.col.darkened(0.5), a), 700)
		Art.text(p, Vector2(r.position.x + 108 + tw * 0.5 + 12, 0), it.sub, 34, Color(Art.C_TEXT, a), 0, Color.BLACK, 700)
		p.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	func _draw_hint(p: Object, it: Dictionary, pos: Vector2, s: float, a: float) -> void:
		var t: float = it.t
		pos.y += sin(t * 3.0) * 4.0
		p.draw_set_transform(pos, 0.0, Vector2(s, s))
		var tw := Art.text_width(it.text, 34, 700)
		var w := tw + 130.0
		var r := Rect2(Vector2(-w * 0.5, -46), Vector2(w, 92))
		Art.glossy_rrect(p, r, 34.0, Color(Color("fff7fb"), a * 0.97), Color(it.col.darkened(0.2), a), a, a * 0.8)
		var ic := Vector2(r.position.x + 52, 0)
		Art.glossy_disc(p, ic, 32.0, Color(it.col, a), 0.0)
		Art.icon(p, it.icon, ic, 34.0, Color(1, 1, 1, a))
		Art.text(p, Vector2(ic.x + 44 + tw * 0.5, 0), it.text, 34, Color(Art.C_TEXT, a), 0, Color.BLACK, 700)
		p.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	## Zone banner: sweeping ribbon, "ZONE n" tag, theme name, coin bonus chip.
	func _draw_zone(p: Object, it: Dictionary, pos: Vector2, s: float, a: float) -> void:
		var t: float = it.t
		var col: Color = it.col
		var sweep := clampf(t / 0.35, 0.0, 1.0)
		var w := 720.0 * (1.0 - pow(1.0 - sweep, 3.0))
		var band := Rect2(Vector2(pos.x - w * 0.5, pos.y - 70), Vector2(w, 140))
		p.draw_colored_polygon(PackedVector2Array([band.position + Vector2(0, 10), Vector2(band.end.x, band.position.y),
			band.end - Vector2(0, 10), Vector2(band.position.x, band.end.y)]), Color(col.darkened(0.35), 0.78 * a))
		p.draw_set_transform(pos, -0.03, Vector2(s, s))
		var tag := Rect2(Vector2(-90, -98), Vector2(180, 50))
		Art.glossy_rrect(p, tag, 25.0, Color(Color.WHITE, a), Color(col.darkened(0.4), a), 0.6 * a, a)
		var chip := Rect2(Vector2(-62, 52), Vector2(124, 44))
		Art.glossy_rrect(p, chip, 22.0, Color(Art.C_GOLD, a), Color(Color("b36b00"), a), 0.6 * a, a)
		Art.icon(p, "coin", Vector2(-34, 74), 30.0, Color(Color("fff2c0"), a))
		Art.text(p, tag.get_center(), it.text, 32, Color(col.darkened(0.45), a), 0, Color.BLACK, 700)
		Art.title(p, Vector2(0, 0), it.sub, 64, col, a)
		Art.text(p, Vector2(14, 74), it.extra, 26, Color(1, 1, 1, a), 5, Color(Color("b36b00"), a), 700)
		p.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	## Run event warning with a 3-2-1 style countdown.
	func _draw_event(p: Object, it: Dictionary, pos: Vector2, s: float, a: float) -> void:
		var t: float = it.t
		var col: Color = it.col
		var left := float(it.count) - t
		var blink := 0.5 + 0.5 * sin(t * 14.0)
		p.draw_set_transform(pos, 0.0, Vector2(s, s))
		var r := Rect2(Vector2(-300, -64), Vector2(600, 128))
		Art.glossy_rrect(p, r, 40.0, Color(Color("2a0f2a"), 0.72 * a), Color(col, (0.6 + 0.4 * blink) * a), 0.0, 0.0)
		p.draw_polyline(Art.closed(Art.rrect_pts(r.grow(6.0), 46.0)), Color(col, 0.5 * blink * a), 4.0, true)
		if left > 0.0:
			var num := int(ceil(left))
			var fk := left - floorf(left)
			var nc := Vector2(0, 112)
			p.draw_circle(nc, 40.0 + 10.0 * fk, Color(col, 0.85 * a))
			Art.text(p, nc, str(num), 52, Color(1, 1, 1, a), 8, Color(col.darkened(0.5), a), 700)
		Art.text(p, Vector2(0, -88), "INCOMING!", 26, Color(Color("ffe46b"), a), 7, Color(0.3, 0.08, 0.2, a), 700)
		Art.title(p, Vector2(0, -14), it.text, 58, col, a)
		Art.text(p, Vector2(0, 36), it.sub, 26, Color(1, 1, 1, a), 0, Color.BLACK, 700)
		p.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	func _draw_streak(p: Object, it: Dictionary, pos: Vector2, s: float, a: float) -> void:
		var col: Color = it.col
		p.draw_set_transform(pos + Vector2(0, -float(it.t) * 10.0), 0.0, Vector2(s, s))
		var tw := maxf(Art.text_width(it.text, 30, 700), Art.text_width(it.sub, 22, 700))
		var r := Rect2(Vector2(-tw * 0.5 - 50, -36), Vector2(tw + 100, 72))
		Art.glossy_rrect(p, r, 30.0, Color(col, a), Color(col.darkened(0.45), a), 0.8 * a, a)
		Art.icon(p, "flame", Vector2(r.position.x + 30, 0), 34.0, Color(1, 1, 1, a))
		Art.text(p, Vector2(14, -12), it.text, 30, Color(1, 1, 1, a), 6, Color(col.darkened(0.55), a), 700)
		Art.text(p, Vector2(14, 18), it.sub, 22, Color(Color("fff2c0"), a), 5, Color(col.darkened(0.55), a), 700)
		p.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## CLOSE! / PERFECT! / SMASH! popups: the title pops where it happened, then the points fly into the score.
class Popups extends Widget:
	const POP_T := 0.42
	const FLY_T := 0.42
	var hud: Object = null
	var target := Vector2(360, 60)
	var _items: Array = []
	var _had := false

	func add(pos: Vector2, title: String, points: String, col: Color) -> void:
		if _items.size() >= 6:
			_items.pop_front()
		pos.x = clampf(pos.x, 130.0, size.x - 130.0 if size.x > 300.0 else 590.0)
		pos.y = clampf(pos.y, 300.0, (size.y if size.y > 600.0 else 1280.0) - 200.0)
		_items.append({"p": pos, "title": title, "pts": points, "col": col, "t": 0.0, "arrived": false})

	func clear() -> void:
		_items.clear()

	func active_count() -> int:
		return _items.size()

	func _process(delta: float) -> void:
		var rdt := rd(delta)
		var i := _items.size() - 1
		while i >= 0:
			var it: Dictionary = _items[i]
			it.t = float(it.t) + rdt
			if not it.arrived and float(it.t) >= POP_T + FLY_T:
				it.arrived = true
				if hud != null:
					hud.pop_score()
			if float(it.t) >= POP_T + FLY_T + 0.05:
				_items.remove_at(i)
			i -= 1
		if not _items.is_empty():
			queue_redraw()
			_had = true
		elif _had:
			_had = false
			queue_redraw()

	func _paint(p: Object) -> void:
		for it in _items:
			var t: float = it.t
			var col: Color = it.col
			var p0: Vector2 = it.p
			# title: elastic pop, then fade
			var ta := clampf((POP_T + 0.25 - t) / 0.25, 0.0, 1.0)
			if ta > 0.0:
				var k := clampf(t / 0.3, 0.0, 1.0)
				var s := 1.0 + sin(k * PI * 2.2) * (1.0 - k) * 0.5
				if t < 0.06:
					s = t / 0.06 * 1.3
				p.draw_set_transform(p0 + Vector2(0, -t * 30.0), -0.05, Vector2(s, s))
				Art.title(p, Vector2.ZERO, it.title, 46, col, ta)
				p.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			# points: sit under the title, then fly (ease-in) to the score counter
			var f := clampf((t - POP_T) / FLY_T, 0.0, 1.0)
			var e := f * f
			var start := p0 + Vector2(0, 44)
			var ctrl := Vector2(lerpf(start.x, target.x, 0.2), minf(start.y, target.y) + 160.0)
			var q := start.lerp(ctrl, e).lerp(ctrl.lerp(target, e), e)
			var ps := lerpf(1.0, 0.6, e)
			Art.text(p, q, it.pts, int(34 * ps), Color(1, 1, 1, 1.0 - 0.3 * e), 7, Color(col.darkened(0.5), 1.0), 700)


## Mid-run toast pills (Notify autoload) sit right under the HUD top bar; Notify adds the safe-area inset itself.
func _set_notify_top(y: float) -> void:
	var n := get_node_or_null("/root/Notify")
	if n != null and "game_top_y" in n:
		n.set("game_top_y", y)


func _exit_tree() -> void:
	_set_notify_top(262.0)
