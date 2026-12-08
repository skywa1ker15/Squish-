extends SceneTree
## Unit checks for the game module's pure logic: RunState scoring / combo / HP / energy / milestones and
## InputController gestures (relative drag, HUD-button filtering, pinch, double-tap, dual split control).
## Run: godot --headless --path . -s res://tests/test_game_rules.gd

var fails := 0


func check(cond: bool, msg: String) -> void:
	print(("PASS " if cond else "FAIL ") + msg)
	if not cond:
		fails += 1


class FakeHud extends RefCounted:
	var held := {}
	func button_at(p: Vector2) -> String:
		return "squeeze" if p.distance_to(Vector2(600, 1000)) < 60.0 else ""
	func set_button_held(id: String, on: bool) -> void:
		held[id] = on


func _initialize() -> void:
	await process_frame
	var RunState: GDScript = load("res://scripts/game/run_state.gd")
	var r: RefCounted = RunState.new()
	r.configure("endless", "candy", "none", 1)
	check(r.hp == 3 and is_equal_approx(r.energy, Tuning.ENERGY_START), "fresh run: 3 HP, start energy")
	var res: Dictionary = r.add_droplet("common", false)
	check(res.points == 10 and r.combo == 1 and is_equal_approx(r.multiplier(), 1.0), "common droplet: +10, combo 1, x1")
	for i in 4:
		res = r.add_droplet("common", false)
	check(r.combo == 5 and is_equal_approx(r.multiplier(), 1.5) and res.mult_up, "combo 5 -> x1.5 (mult_up)")
	res = r.add_droplet("rare", false)
	check(res.points == 75 and r.rares == 1, "rare at x1.5 = 75 points")
	for i in 3:
		res = r.add_droplet("common", true)
	check(r.combo == 12, "split pickups add +2 combo (%d)" % r.combo)
	check(r.next_combo_milestone_idx == 1, "combo milestone 10 passed once")
	r.add_droplet("multi", false)
	check(r.multi_active(), "multi droplet starts 2x boost")
	var before: float = r.drop_points
	res = r.add_droplet("common", false)
	check(is_equal_approx(r.drop_points - before, 10.0 * r.multiplier() * 2.0), "multi doubles points")
	var ev: Dictionary = r.tick(Tuning.COMBO_WINDOW + 0.01, 0.0, true)
	check(ev.combo_lost > 0 and r.combo == 0, "combo breaks after COMBO_WINDOW")
	# score milestone from distance
	ev = r.tick(1.0, Tuning.SCORE_MILESTONE / Tuning.DISTANCE_SCORE_PER_PX, true)
	check(ev.score_milestone == Tuning.SCORE_MILESTONE, "score milestone reported")
	# damage / invulnerability / heal
	check(r.take_hit() and r.hp == 2, "hit takes 1 HP")
	check(not r.take_hit(), "invulnerable right after a hit")
	r.tick(Tuning.INVULN_TIME + 0.01, 0.0, true)
	res = r.add_droplet("heart", false)
	check(res.healed and r.hp == 3, "heart heals")
	res = r.add_droplet("heart", false)
	check(not res.healed and r.hp == 3, "heart at full HP doesn't overheal")
	check(r.coins_earned() >= 1, "coins accrue (%d)" % r.coins_earned())
	var d: Dictionary = r.to_run_dict()
	for k in ["mode", "score", "time", "droplets", "rares", "multis", "best_combo", "splits", "hits", "distance", "coins", "theme", "death_cause", "daily_objective_met"]:
		if not d.has(k):
			check(false, "run dict has " + k)
	check(d.score == r.score(), "run dict complete")
	# modifiers
	var g: RefCounted = RunState.new()
	g.configure("daily", "candy", "glass", 1)
	check(g.max_hp == 1 and g.hp == 1, "glass modifier: 1 HP")
	g.configure("daily", "candy", "split_frenzy", 1)
	check(is_equal_approx(g.split_cost, 15.0), "split_frenzy: cost 15")
	g.configure("daily", "candy", "none", 1)
	g.time = 5.0 * Tuning.LEVEL_SECONDS
	check(is_equal_approx(g.level(), 5.0), "level = time / LEVEL_SECONDS")

	# ---------------------------------------------------------------- skill systems (overhaul)
	var sk: RefCounted = RunState.new()
	sk.configure("endless", "candy", "none", 3)
	check(sk.score() == 0 and sk.fever == 0.0 and not sk.fever_active(), "skills: fresh run has no fever / bonus")
	sk.add_droplet("common", false)
	sk.add_droplet("common", false)
	sk.combo_timer = 0.1
	var nm: Dictionary = sk.add_near_miss()
	check(nm.points == Tuning.NEAR_MISS_SCORE and sk.near_misses == 1, "near miss: +%d points (%d)" % [Tuning.NEAR_MISS_SCORE, nm.points])
	check(is_equal_approx(sk.combo_timer, Tuning.COMBO_WINDOW) and sk.combo == 2, "near miss keeps the combo alive")
	check(sk.fever > 0.0 and sk.score() >= Tuning.NEAR_MISS_SCORE + 20, "near miss feeds fever + score (%d)" % sk.score())
	var pf: Dictionary = sk.add_perfect()
	check(sk.perfects == 1 and sk.combo == 3 and pf.points > 0, "perfect squeeze: combo step + points")
	var sm: Dictionary = sk.add_smash()
	check(sk.smashes == 1 and sm.points > 0, "smash scores")
	# fever fills, runs FEVER_TIME, triples droplets, then ends
	sk.fever = Tuning.FEVER_MAX - 1.0
	var became_full: bool = sk.add_fever(5.0)
	check(became_full and sk.fever_ready(), "fever meter fills (just-full reported once)")
	check(not sk.add_fever(5.0), "full meter doesn't re-report")
	sk.start_fever()
	check(sk.fever_active() and sk.fevers == 1, "fever starts")
	var base_pts: float = 10.0 * sk.multiplier() * sk.gain_mult()
	var dres: Dictionary = sk.add_droplet("common", false)
	check(is_equal_approx(float(dres.points), round(base_pts * 3.0)) or absi(int(dres.points) - int(round(10.0 * sk.multiplier() * 3.0))) <= 1,
		"fever triples droplet points (%d)" % dres.points)
	check(not sk.add_fever(50.0), "no fever gain during fever")
	var fe := false
	for i in int(Tuning.FEVER_TIME * 10.0) + 2:
		var e2: Dictionary = sk.tick(0.1, 0.0, true)
		fe = fe or e2.fever_end
	check(fe and not sk.fever_active() and sk.fever == 0.0, "fever ends after FEVER_TIME")
	# streak tiers & clean-play multiplier
	var st: RefCounted = RunState.new()
	st.configure("endless", "candy", "none", 4)
	var ups := []
	for i in 1300:
		var e3: Dictionary = st.tick(0.1, 200.0, true)
		if e3.streak_up > 0:
			ups.append(e3.streak_up)
	check(ups == [1, 2, 3, 4], "streak tiers 1..4 over 130 s of clean play (%s)" % str(ups))
	check(st.streak_mult() > 1.0 and st.bonus_points > 0.0, "streak multiplies distance score (bonus %.0f)" % st.bonus_points)
	st.invuln = 0.0
	st.take_hit()
	check(st.streak_tier() == 0 and is_equal_approx(st.streak_mult(), 1.0), "hit resets the streak")
	# rush boost doubles gains
	st.score_boost = 2.0
	check(is_equal_approx(st.gain_mult(), 2.0), "event score boost x2")
	st.score_boost = 1.0
	var cl: int = st.add_clutch()
	check(cl == RunState.CLUTCH_SCORE and st.clutches == 1, "clutch bonus")
	st.bonus_coins = 10
	check(st.coins_earned() >= 10, "zone / event bonus coins count")
	var rd2: Dictionary = st.to_run_dict()
	for key in ["near_misses", "dashes", "smashes", "perfects", "fevers", "zones", "events"]:
		check(rd2.has(key), "run dict has v1.1 key " + key)
	check(int(rd2.zones) == 1, "zones = highest zone number (1 = first)")

	# ---------------------------------------------------------------- batching pen
	var Pen: GDScript = load("res://scripts/game/hud_pen.gd")
	var Art: GDScript = load("res://scripts/game/game_art.gd")
	var ci := Node2D.new()
	root.add_child(ci)
	var pen: RefCounted = Pen.new()
	var drawn := [0]
	ci.draw.connect(func() -> void:
		pen.begin(ci)
		Art.glossy_disc(pen, Vector2(100, 100), 40.0, Color.RED)
		Art.glossy_rrect(pen, Rect2(10, 10, 200, 60), 30.0, Color.BLUE)
		Art.icon(pen, "heart", Vector2(50, 50), 30.0, Color.WHITE)
		Art.text(pen, Vector2(60, 60), "12,345", 40, Color.WHITE, 6)
		Art.glossy_disc(pen, Vector2(200, 100), 40.0, Color.GREEN)
		pen.end()
		drawn[0] = pen.draw_calls)
	ci.queue_redraw()
	await process_frame
	await process_frame
	check(drawn[0] == 2, "pen batches ~20 shapes into 1 draw per run between texts (%d)" % drawn[0])
	ci.queue_free()

	# ---------------------------------------------------------------- input
	var IC: GDScript = load("res://scripts/game/input_controller.gd")
	var inp: Node = IC.new()
	var hud := FakeHud.new()
	inp.hud = hud
	root.add_child(inp)
	await process_frame
	inp.sensitivity = 1.0
	var started := [false]
	var splits := [0]
	inp.first_input.connect(func() -> void: started[0] = true)
	inp.split_requested.connect(func() -> void: splits[0] += 1)
	inp.inject_touch(0, true, Vector2(300, 800))
	inp.inject_drag(0, Vector2(340, 780))
	var mv: Dictionary = inp.consume(1.0 / 60.0)
	check(started[0] and mv.began and mv.active and mv.main.is_equal_approx(Vector2(40, -20)), "relative drag delta")
	# touch on a HUD button never drives
	inp.inject_touch(1, true, Vector2(600, 1000))
	inp.inject_drag(1, Vector2(650, 900))
	mv = inp.consume(1.0 / 60.0)
	check(mv.main == Vector2.ZERO and inp.squeeze_on and hud.held.get("squeeze", false), "HUD SQUEEZE held, touch ignored for drag")
	inp.inject_touch(1, false, Vector2(650, 900))
	check(not inp.squeeze_on, "SQUEEZE released")
	inp.inject_touch(0, false, Vector2(340, 780))
	# pinch in
	inp.inject_touch(2, true, Vector2(200, 600))
	inp.inject_touch(3, true, Vector2(520, 600))
	for k in 6:
		inp.inject_drag(2, Vector2(200 + k * 25, 600))
		inp.inject_drag(3, Vector2(520 - k * 25, 600))
	check(inp.squeeze_on, "pinch-in squeezes")
	inp.inject_drag(2, Vector2(150, 600))
	inp.inject_drag(3, Vector2(570, 600))
	check(not inp.squeeze_on, "spreading fingers ends the pinch")
	inp.inject_touch(2, false, Vector2(150, 600))
	inp.inject_touch(3, false, Vector2(570, 600))
	inp.consume(0.0)
	# dual split control
	inp.split_mode = true
	inp.inject_touch(4, true, Vector2(150, 900))
	inp.inject_touch(5, true, Vector2(560, 900))
	inp.inject_drag(4, Vector2(130, 880))
	inp.inject_drag(5, Vector2(600, 890))
	mv = inp.consume(1.0 / 60.0)
	check(mv.dual and mv.left.is_equal_approx(Vector2(-20, -20)) and mv.right.is_equal_approx(Vector2(40, -10)), "two fingers drive their own halves")
	inp.inject_touch(4, false, Vector2(130, 880))
	inp.inject_touch(5, false, Vector2(600, 890))
	inp.split_mode = false
	# double tap
	for k in 3:
		await process_frame
	var s0: int = splits[0]
	inp.inject_touch(6, true, Vector2(360, 700))
	await process_frame
	inp.inject_touch(6, false, Vector2(360, 700))
	await process_frame
	inp.inject_touch(6, true, Vector2(364, 704))
	check(splits[0] == s0 + 1, "double-tap requests split")
	inp.inject_touch(6, false, Vector2(364, 704))
	inp.queue_free()
	print("RESULT: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails > 0 else 0)
