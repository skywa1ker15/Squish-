extends CanvasLayer
## In-game HUD (layer 10): score with bouncy count-up, best, HP hearts, gooey energy bar, combo badge,
## multi (2x) timer, daily objective, SPLIT / SQUEEZE / PAUSE buttons, banners, optional FPS.
## Every widget is drawn procedurally and ignores mouse events: the InputController tracks touches per index
## and asks button_at() so a held SQUEEZE works while another finger drags.

const Art := preload("res://scripts/game/game_art.gd")

var run: RefCounted = null            ## RunState
var player: Node = null               ## PlayerController
var daily: Dictionary = {}            ## daily challenge (empty in endless)
var best := 0
var left_handed := false

var root: Control
var score_w: ScoreDisplay
var hearts_w: Hearts
var energy_w: EnergyBar
var combo_w: ComboBadge
var objective_w: ObjectiveBar
var banners: Banners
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
var _last_score := 0
var _last_combo := 0
var _split_was_ready := false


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
	combo_w = ComboBadge.new()
	objective_w = ObjectiveBar.new()
	split_btn = ActionButton.new()
	split_btn.setup("split", "split", "SPLIT", Art.C_GRAPE, 72.0)
	squeeze_btn = ActionButton.new()
	squeeze_btn.setup("squeeze", "squeeze", "SQUEEZE", Art.C_MINT, 60.0)
	pause_btn = ActionButton.new()
	pause_btn.setup("pause", "pause", "", Color("fff3f8"), 50.0)
	pause_btn.icon_col = Art.C_TEXT
	banners = Banners.new()
	for w in [banners, score_w, hearts_w, energy_w, combo_w, objective_w, split_btn, squeeze_btn, pause_btn]:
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
	score_w.position = Vector2(view.x * 0.5 - 160, y0)
	score_w.size = Vector2(320, 120)
	pause_btn.center = Vector2(view.x - 72, y0 + 54)
	combo_w.position = Vector2(view.x * 0.5 - 130, y0 + 126)
	combo_w.size = Vector2(260, 84)
	objective_w.position = Vector2(view.x * 0.5 - 200, y0 + 214)
	objective_w.size = Vector2(400, 52)
	var bx := 112.0 if left_handed else view.x - 112.0
	var by := view.y - _safe_bottom - 128.0
	split_btn.center = Vector2(bx, by)
	squeeze_btn.center = Vector2(bx, by - 176.0)
	banners.position = Vector2.ZERO
	banners.size = view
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
	# hearts
	if int(run.hp) != _last_hp:
		hearts_w.set_hp(int(run.hp), int(run.max_hp), false)
		_last_hp = int(run.hp)
	# energy
	energy_w.value = float(run.energy)
	energy_w.threshold = float(run.split_cost)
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
	squeeze_btn.is_ready = player != null and bool(player.squeezing)
	if fps_label.visible:
		fps_label.text = "%d FPS" % Engine.get_frames_per_second()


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


func new_best_flash() -> void:
	score_w.new_best()


# ====================================================================== widgets

class ScoreDisplay extends Control:
	var target := 0
	var shown := 0.0
	var best := 0
	var _scale := 1.0
	var _sv := 0.0
	var _t := 0.0
	var _nb := 0.0          ## "new best" glow timer
	var _last_int := 0

	func pop(amount: float) -> void:
		_sv += amount * 18.0

	func new_best() -> void:
		_nb = 2.2
		_sv += 4.0

	func _process(delta: float) -> void:
		var rdt := delta / maxf(Engine.time_scale, 0.01)
		_t += rdt
		_nb = maxf(0.0, _nb - rdt)
		var diff := float(target) - shown
		if diff > 0.0:
			shown = minf(float(target), shown + maxf(diff * (1.0 - exp(-rdt * 9.0)), 30.0 * rdt))
		else:
			shown = float(target)
		var si := int(shown)
		if si / 100 != _last_int / 100 and si - _last_int >= 10:
			_sv += 1.1
		_last_int = si
		_sv += (-(_scale - 1.0) * 380.0 - _sv * 16.0) * rdt
		_scale += _sv * rdt
		queue_redraw()

	func _draw() -> void:
		var c := Vector2(size.x * 0.5, 46.0)
		var s := clampf(_scale, 0.7, 1.5)
		draw_set_transform(c, 0.0, Vector2(s, s))
		var col := Color.WHITE
		if _nb > 0.0:
			col = Color.WHITE.lerp(Art.C_LEMON, 0.5 + 0.5 * sin(_t * 14.0))
		Art.text(self, Vector2.ZERO, Art.thousands(int(shown)), 70, col, 14, Color(0.29, 0.1, 0.27, 0.95), 700, 1.0)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		var bt := "BEST " + Art.thousands(best)
		var bw := Art.text_width(bt, 24, 600)
		var by := 100.0
		Art.icon(self, "trophy", Vector2(size.x * 0.5 - bw * 0.5 - 16.0, by), 26.0, Art.C_LEMON)
		Art.text(self, Vector2(size.x * 0.5 + 12.0, by), bt, 24, Color(1, 1, 1, 0.95), 8, Color(0.29, 0.1, 0.27, 0.85), 600)


class Hearts extends Control:
	var hp := 3
	var max_hp := 3
	var _pop: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0]
	var _lost: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0]
	var _t := 0.0

	func set_hp(p_hp: int, p_max: int, instant: bool) -> void:
		var old := hp
		hp = p_hp
		max_hp = mini(p_max, 5)
		if instant:
			return
		for i in max_hp:
			if i < hp and i >= old:
				_pop[i] = 1.0
			elif i >= hp and i < old:
				_lost[i] = 1.0

	func _process(delta: float) -> void:
		var rdt := delta / maxf(Engine.time_scale, 0.01)
		_t += rdt
		for i in 5:
			_pop[i] = maxf(0.0, _pop[i] - rdt * 2.2)
			_lost[i] = maxf(0.0, _lost[i] - rdt * 1.6)
		queue_redraw()

	func _draw() -> void:
		for i in max_hp:
			var c := Vector2(30.0 + i * 60.0, 28.0)
			var r := 25.0
			if i < hp:
				var s := 1.0 + 0.45 * sin(_pop[i] * PI) * _pop[i]
				if hp == 1 and max_hp > 1:
					s *= 1.0 + 0.12 * maxf(0.0, sin(_t * 7.5)) ** 4.0
				_full_heart(c, r * s)
			else:
				_empty_heart(c, r)
				if _lost[i] > 0.0:
					var k := _lost[i]
					var s2 := 1.0 + (1.0 - k) * 0.9
					var col := Color(Art.C_HEART, k * k)
					draw_colored_polygon(Art.heart_pts(c, r * s2), Color(col, col.a * 0.55))
					for j in 6:
						var a := TAU * j / 6.0 + 0.4
						var p := c + Vector2(cos(a), sin(a)) * (1.0 - k) * 46.0
						draw_circle(p, 5.0 * k, Color(Art.C_HEART.lightened(0.2), k))

	func _full_heart(c: Vector2, r: float) -> void:
		var pts := Art.heart_pts(c + Vector2(0, 3), r)
		draw_colored_polygon(pts, Color(0.25, 0.04, 0.16, 0.25))
		pts = Art.heart_pts(c, r)
		Art.vgrad_poly(self, pts, Art.C_HEART.lightened(0.25), Art.C_HEART.darkened(0.12))
		draw_polyline(Art.closed(pts), Color("a3123f"), 3.0, true)
		draw_colored_polygon(Art.ellipse_pts(c + Vector2(-r * 0.36, -r * 0.3), r * 0.26, r * 0.15, -0.6, 14), Color(1, 1, 1, 0.65))
		draw_circle(c + Vector2(r * 0.4, -r * 0.34), r * 0.07, Color(1, 1, 1, 0.7))

	func _empty_heart(c: Vector2, r: float) -> void:
		var pts := Art.heart_pts(c, r)
		draw_colored_polygon(pts, Color(0.25, 0.06, 0.2, 0.3))
		draw_polyline(Art.closed(pts), Color(1, 1, 1, 0.55), 3.0, true)


class EnergyBar extends Control:
	var value := 20.0
	var threshold := 35.0
	var _shown := 20.0
	var _vel := 0.0
	var _t := 0.0
	var _splash := 0.0
	var _bubbles := PackedVector3Array()    ## x01, y01, speed

	func _init() -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = 42
		for i in 9:
			_bubbles.append(Vector3(rng.randf(), rng.randf(), rng.randf_range(0.25, 0.7)))

	func splash(amount: float) -> void:
		_vel += amount * 6.0
		_splash = minf(1.0, _splash + 0.5)

	func _process(delta: float) -> void:
		var rdt := delta / maxf(Engine.time_scale, 0.01)
		_t += rdt
		_splash = maxf(0.0, _splash - rdt * 2.0)
		# gooey spring toward the value (overshoots a little)
		_vel += ((value - _shown) * 90.0 - _vel * 11.0) * rdt
		_shown += _vel * rdt
		for i in _bubbles.size():
			var b := _bubbles[i]
			b.x += b.z * rdt * 0.22
			if b.x > 1.0:
				b.x -= 1.0
			_bubbles[i] = b
		queue_redraw()

	func _draw() -> void:
		var h := size.y - 8.0
		var r := Rect2(Vector2(22, 4), Vector2(size.x - 22.0, h))
		# track
		draw_colored_polygon(Art.rrect_pts(Rect2(r.position + Vector2(0, 3), r.size), h * 0.5), Color(0.2, 0.04, 0.16, 0.25))
		var track := Art.rrect_pts(r, h * 0.5)
		draw_colored_polygon(track, Color(0.24, 0.07, 0.22, 0.55))
		var f01 := clampf(_shown / Tuning.ENERGY_MAX, 0.0, 1.0)
		var full := value >= threshold
		var c_top := Color("7ff5ff") if full else Color("ffe46b")
		var c_bot := Color("2fc6e8") if full else Color("ff9d2e")
		if f01 > 0.004:
			var fw := maxf(h, r.size.x * f01)
			var pts := _goo_poly(r.position, fw, h, absf(_vel) * 0.03 + _splash * 2.5)
			Art.vgrad_poly(self, pts, c_top, c_bot)
			# bubbles inside the goo
			for b in _bubbles:
				var bx := r.position.x + 8.0 + b.x * (fw - 16.0)
				var by := r.position.y + h * (0.3 + 0.5 * b.y) + sin(_t * 3.0 + b.y * 9.0) * 2.0
				draw_circle(Vector2(bx, by), 2.0 + b.z * 3.0, Color(1, 1, 1, 0.35))
			# gloss
			var g := Rect2(r.position + Vector2(h * 0.35, h * 0.14), Vector2(maxf(0.0, fw - h * 0.7), h * 0.26))
			if g.size.x > 4.0:
				draw_colored_polygon(Art.rrect_pts(g, g.size.y * 0.5), Color(1, 1, 1, 0.45))
		# split cost marker
		var mx := r.position.x + r.size.x * clampf(threshold / Tuning.ENERGY_MAX, 0.0, 1.0)
		draw_line(Vector2(mx, r.position.y + 3), Vector2(mx, r.end.y - 3), Color(1, 1, 1, 0.85), 3.0, true)
		draw_colored_polygon(PackedVector2Array([Vector2(mx - 6, r.position.y - 4), Vector2(mx + 6, r.position.y - 4), Vector2(mx, r.position.y + 4)]), Color(1, 1, 1, 0.95))
		draw_polyline(Art.closed(track), Color(1, 1, 1, 0.85), 3.0, true)
		# bolt badge
		var bc := Vector2(20, size.y * 0.5)
		var glow := 0.5 + 0.5 * sin(_t * 6.0) if full else 0.0
		if full:
			draw_circle(bc, 25.0 + glow * 3.0, Color(c_top, 0.3))
		Art.glossy_disc(self, bc, 21.0, Color("ffcf3a") if not full else Color("4fd8f0"), 0.8)
		Art.icon(self, "bolt", bc, 26.0, Color.WHITE)

	func _goo_poly(p0: Vector2, fw: float, h: float, amp: float) -> PackedVector2Array:
		var pts := PackedVector2Array()
		var rad := h * 0.5
		var cl := p0 + Vector2(rad, rad)
		for i in 9:
			var a := PI * 0.5 + PI * float(i) / 8.0
			pts.append(cl + Vector2(cos(a), sin(a)) * rad)
		amp = minf(amp, 5.0) + 1.2
		var seg := maxi(2, int((fw - h) / 10.0))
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


class ComboBadge extends Control:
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
		var rdt := delta / maxf(Engine.time_scale, 0.01)
		_t += rdt
		_lost_t = maxf(0.0, _lost_t - rdt * 1.3)
		var want := 1.0 if combo >= 2 else 0.0
		_vis = move_toward(_vis, want, rdt * 6.0)
		_sv += ((want - _scale) * 300.0 - _sv * 15.0) * rdt
		_scale += _sv * rdt
		queue_redraw()

	func _draw() -> void:
		var c := Vector2(size.x * 0.5, 30.0)
		if _lost_t > 0.0 and combo < 2:
			var k := _lost_t
			Art.text(self, c + Vector2(0, (1.0 - k) * 18.0), "COMBO LOST", 26, Color(1, 1, 1, k * 0.9), 7, Color(0.3, 0.08, 0.25, 0.8), 700)
		if _vis <= 0.01 and _scale < 0.05:
			return
		var s := clampf(_scale, 0.0, 1.6)
		var shake := 0.0
		if timer01 < 0.3 and combo >= 2:
			shake = sin(_t * 50.0) * 2.0
		draw_set_transform(c + Vector2(shake, 0), sin(_t * 3.0) * 0.03, Vector2(s, s))
		var col := _tier_col()
		var mt := "x%s" % (str(int(mult)) if is_equal_approx(mult, floorf(mult)) else "%.1f" % mult)
		var w := 190.0
		var r := Rect2(Vector2(-w * 0.5, -27), Vector2(w, 54))
		Art.glossy_rrect(self, r, 27.0, col, col.darkened(0.45), 1.0, 1.0)
		Art.text(self, Vector2(-w * 0.5 + 46, 0), mt, 36, Color.WHITE, 8, col.darkened(0.5), 700)
		Art.text(self, Vector2(32, -9), "COMBO", 17, Color(1, 1, 1, 0.92), 0, Color.BLACK, 600)
		Art.text(self, Vector2(32, 12), str(combo), 25, Color.WHITE, 6, col.darkened(0.5), 700)
		# combo window timer
		var tb := Rect2(Vector2(-w * 0.5 + 20, 31), Vector2((w - 40.0), 7))
		draw_colored_polygon(Art.rrect_pts(tb, 3.5), Color(0.2, 0.05, 0.18, 0.35))
		if timer01 > 0.0:
			draw_colored_polygon(Art.rrect_pts(Rect2(tb.position, Vector2(maxf(7.0, tb.size.x * timer01), 7)), 3.5), Color(1, 1, 1, 0.9))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		# 2x multi boost chip
		if multi01 > 0.0:
			var mc := c + Vector2(w * 0.5 + 36.0, 0)
			var pul := 1.0 + 0.06 * sin(_t * 9.0)
			draw_circle(mc, 27.0 * pul, Color(0.2, 0.05, 0.18, 0.3))
			Art.glossy_disc(self, mc, 24.0 * pul, Color("ff5cc8"), 0.0)
			draw_arc(mc, 29.0, -PI * 0.5, -PI * 0.5 + TAU * multi01, 32, Color.WHITE, 4.0, true)
			Art.text(self, mc, "2x", 22, Color.WHITE, 5, Color("7b1d5e"), 700)


class ObjectiveBar extends Control:
	var desc := ""
	var value := 0
	var target := 1
	var _shown := 0.0
	var _done_t := 0.0
	var _was_done := false

	func _process(delta: float) -> void:
		var rdt := delta / maxf(Engine.time_scale, 0.01)
		var f := clampf(float(value) / float(maxi(target, 1)), 0.0, 1.0)
		_shown = lerpf(_shown, f, 1.0 - exp(-rdt * 6.0))
		var done := value >= target
		if done and not _was_done:
			_done_t = 1.0
		_was_done = done
		_done_t = maxf(0.0, _done_t - rdt)
		queue_redraw()

	func _draw() -> void:
		var r := Rect2(Vector2(0, 8), Vector2(size.x, 38))
		draw_colored_polygon(Art.rrect_pts(Rect2(r.position + Vector2(0, 3), r.size), 19), Color(0.2, 0.04, 0.16, 0.22))
		draw_colored_polygon(Art.rrect_pts(r, 19), Color(1, 1, 1, 0.9))
		var done := value >= target
		var col := Art.C_MINT if done else Color("ffb84d")
		if _shown > 0.004:
			var fr := Rect2(r.position + Vector2(4, 4), Vector2(maxf(30.0, (r.size.x - 8.0) * _shown), r.size.y - 8.0))
			Art.vgrad_poly(self, Art.rrect_pts(fr, 15), col.lightened(0.2), col.darkened(0.05))
		draw_polyline(Art.closed(Art.rrect_pts(r, 19)), Color(0.29, 0.1, 0.27, 0.35), 2.0, true)
		Art.icon(self, "check" if done else "target", Vector2(24, r.get_center().y), 24.0, Art.C_TEXT)
		var txt := "%s  %s/%s" % [desc, Art.thousands(mini(value, target)), Art.thousands(target)]
		if done:
			txt = "DAILY GOAL COMPLETE!"
		Art.text(self, Vector2(size.x * 0.5 + 12, r.get_center().y), txt, 20, Art.C_TEXT, 0, Color.BLACK, 600)
		if _done_t > 0.0:
			draw_polyline(Art.closed(Art.rrect_pts(r.grow(6.0 * (1.0 - _done_t)), 22)), Color(Art.C_MINT, _done_t), 4.0, true)


class ActionButton extends Control:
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
	var is_ready := false     ## glow / active state
	var dim := false
	var _held := false
	var _scale := 1.0
	var _sv := 0.0
	var _t := 0.0
	var _flash := 0.0

	func setup(p_id: String, p_icon: String, p_label: String, p_col: Color, p_radius: float) -> void:
		id = p_id
		icon_name = p_icon
		label = p_label
		base_col = p_col
		radius = p_radius
		if p_id == "split":
			ring = 0.0

	func relayout() -> void:
		var e := radius + 24.0
		position = center - Vector2(e, e)
		size = Vector2(e, e) * 2.0

	## Generous touch target (>= 120 px even for the pause button).
	func hit(p: Vector2) -> bool:
		return p.distance_to(center) <= maxf(radius + 14.0, 62.0)

	func set_held(on: bool) -> void:
		if on and not _held:
			_sv -= 4.0
		elif not on and _held:
			_sv += 3.0
		_held = on

	func flash() -> void:
		_flash = 1.0
		_sv += 3.5

	func _process(delta: float) -> void:
		var rdt := delta / maxf(Engine.time_scale, 0.01)
		_t += rdt
		_flash = maxf(0.0, _flash - rdt * 2.0)
		var tgt := 0.88 if _held else 1.0
		_sv += ((tgt - _scale) * 420.0 - _sv * 18.0) * rdt
		_scale += _sv * rdt
		queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var r := radius * clampf(_scale, 0.6, 1.3)
		var col := base_col
		if dim:
			col = base_col.lerp(Color("b9a7c2"), 0.65)
		if _held:
			col = col.darkened(0.12)
		# ready halo
		if is_ready and not dim and id != "pause":
			var p := 0.5 + 0.5 * sin(_t * 5.0)
			draw_circle(c, r + 10.0 + p * 6.0, Color(base_col.lightened(0.15), 0.3 + 0.15 * p))
		if _flash > 0.0:
			draw_arc(c, r + 8.0 + (1.0 - _flash) * 26.0, 0, TAU, 48, Color(1, 1, 1, _flash), 6.0 * _flash + 1.0, true)
		Art.glossy_disc(self, c, r, col, 1.0)
		# cooldown sweep
		if cooldown > 0.0:
			var pts := PackedVector2Array([c])
			var n := 32
			for i in n + 1:
				var a := -PI * 0.5 + TAU * cooldown * float(i) / float(n)
				pts.append(c + Vector2(cos(a), sin(a)) * (r - 2.0))
			if pts.size() >= 3:
				draw_colored_polygon(pts, Color(0.18, 0.05, 0.2, 0.4))
		var ic := icon_col
		var iy := -r * 0.12 if label != "" else 0.0
		Art.icon(self, icon_name, c + Vector2(0, iy + 2.0), r * 0.82, Color(0.2, 0.05, 0.18, 0.25))
		Art.icon(self, icon_name, c + Vector2(0, iy), r * 0.82, ic)
		if label != "":
			Art.text(self, c + Vector2(0, r * 0.5), label, int(r * 0.27), Color.WHITE, 5, col.darkened(0.45), 700)
		# energy / time ring
		if ring >= 0.0:
			draw_arc(c, r + 8.0, 0, TAU, 64, Color(0.2, 0.05, 0.18, 0.4), 9.0, true)
			if ring > 0.0:
				draw_arc(c, r + 8.0, -PI * 0.5, -PI * 0.5 + TAU * ring, maxi(8, int(64 * ring)), ring_col, 7.0, true)
				var ea := -PI * 0.5 + TAU * ring
				draw_circle(c + Vector2(cos(ea), sin(ea)) * (r + 8.0), 4.5, Color.WHITE)


class Banners extends Control:
	## {text, sub, col, kind, t, life, pos, icon}
	const CENTER := ["milestone", "combo", "best", "warn"]
	var _items: Array = []
	var _queue: Array = []
	var _t := 0.0

	func add(text: String, sub: String, col: Color, kind: String, view: Vector2, safe_top: float) -> void:
		var y := view.y * 0.3
		var life := 1.5
		match kind:
			"new":
				y = safe_top + 300.0
				life = 2.2
			"combo":
				y = view.y * 0.34
				life = 1.4
			"warn":
				y = view.y * 0.4
				life = 1.6
			"best":
				y = view.y * 0.3
				life = 1.8
		var item := {"text": text, "sub": sub, "col": col, "kind": kind, "t": 0.0, "life": life,
			"pos": Vector2(view.x * 0.5, y), "icon": ""}
		if CENTER.has(kind):
			# one centre-stage banner at a time: hurry the current one off and queue this one
			for q in _queue:
				if q.kind == kind:
					_queue.erase(q)
					break
			var cur := _center_active()
			if not cur.is_empty():
				cur.life = minf(float(cur.life), float(cur.t) + 0.25)
				_queue.append(item)
				return
		else:
			for it in _items:
				if it.kind == kind:
					_items.erase(it)
					break
		_items.append(item)

	func add_hint(text: String, icon: String, col: Color, view: Vector2) -> void:
		for it in _items:
			if it.kind == "hint":
				_items.erase(it)
				break
		_items.append({"text": text, "sub": "", "col": col, "kind": "hint", "t": 0.0, "life": 3.4,
			"pos": Vector2(view.x * 0.5, view.y * 0.5), "icon": icon})

	func _center_active() -> Dictionary:
		for it in _items:
			if CENTER.has(it.kind):
				return it
		return {}

	func active_count() -> int:
		return _items.size() + _queue.size()

	func clear() -> void:
		_items.clear()
		_queue.clear()

	func _process(delta: float) -> void:
		var rdt := delta / maxf(Engine.time_scale, 0.01)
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
		queue_redraw()

	func _draw() -> void:
		for it in _items:
			var t: float = it.t
			var life: float = it.life
			var a := clampf((life - t) / 0.25, 0.0, 1.0)
			# elastic pop-in
			var k := clampf(t / 0.45, 0.0, 1.0)
			var s := 1.0 + sin(k * PI * 2.5) * (1.0 - k) * 0.45
			if t < 0.08:
				s = t / 0.08 * 1.2
			var col: Color = it.col
			var p: Vector2 = it.pos
			match str(it.kind):
				"hint":
					_draw_hint(it, p, s, a)
				"new":
					_draw_new(it, p, s, a)
				_:
					p.y -= t * 22.0
					draw_set_transform(p, sin(t * 2.0) * 0.03, Vector2(s, s))
					if it.kind == "combo" or it.kind == "best":
						for j in 12:
							var ang := TAU * j / 12.0 + _t * 0.6
							var r0 := 64.0 + 10.0 * sin(_t * 6.0 + j)
							draw_line(Vector2(cos(ang), sin(ang)) * r0, Vector2(cos(ang), sin(ang)) * (r0 + 40.0), Color(col.lightened(0.4), 0.4 * a), 7.0, true)
					Art.title(self, Vector2.ZERO, it.text, 68, col, a)
					if str(it.sub) != "":
						Art.text(self, Vector2(0, 56), it.sub, 28, Color(1, 1, 1, a), 8, Color(col.darkened(0.55), a), 700)
					draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	func _draw_new(it: Dictionary, p: Vector2, s: float, a: float) -> void:
		draw_set_transform(p, -0.04, Vector2(s, s))
		var tw := Art.text_width(it.sub, 34, 700)
		var w := tw + 150.0
		var r := Rect2(Vector2(-w * 0.5, -34), Vector2(w, 68))
		Art.glossy_rrect(self, r, 34.0, Color(Color.WHITE, a), Color(0.29, 0.1, 0.27, 0.35 * a), a, a)
		var tag := Rect2(Vector2(-w * 0.5 - 14, -26), Vector2(108, 52))
		Art.glossy_rrect(self, tag, 22.0, Color(it.col, a), Color(it.col.darkened(0.4), a), 0.0, a)
		Art.text(self, tag.get_center(), "NEW!", 30, Color(1, 1, 1, a), 6, Color(it.col.darkened(0.5), a), 700)
		Art.text(self, Vector2(r.position.x + 108 + tw * 0.5 + 12, 0), it.sub, 34, Color(Art.C_TEXT, a), 0, Color.BLACK, 700)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	func _draw_hint(it: Dictionary, p: Vector2, s: float, a: float) -> void:
		var t: float = it.t
		p.y += sin(t * 3.0) * 4.0
		draw_set_transform(p, 0.0, Vector2(s, s))
		var tw := Art.text_width(it.text, 34, 700)
		var w := tw + 130.0
		var r := Rect2(Vector2(-w * 0.5, -46), Vector2(w, 92))
		Art.glossy_rrect(self, r, 34.0, Color(Color("fff7fb"), a * 0.97), Color(it.col.darkened(0.2), a), a, a * 0.8)
		var ic := Vector2(r.position.x + 52, 0)
		Art.glossy_disc(self, ic, 32.0, Color(it.col, a), 0.0)
		Art.icon(self, it.icon, ic, 34.0, Color(1, 1, 1, a))
		Art.text(self, Vector2(ic.x + 44 + tw * 0.5, 0), it.text, 34, Color(Art.C_TEXT, a), 0, Color.BLACK, 700)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
