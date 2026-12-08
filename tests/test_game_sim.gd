extends SceneTree
## Headless gameplay simulation: a scripted bot plays ~90 s through the InputController API.
## Run: godot --headless --path . --fixed-fps 60 -s res://tests/test_game_sim.gd
## Asserts: score grows, droplets collected, split + merge happen, hits handled, double-tap / pinch / pause work,
## death -> results, Play Again routes to "game", restart builds a fresh run, Engine.time_scale restored.

var Game: GDScript
var Router: Node
const SIM_SECONDS := 90.0

var fails := 0
var game: Node2D


func check(cond: bool, msg: String) -> void:
	if cond:
		print("PASS ", msg)
	else:
		print("FAIL ", msg)
		fails += 1


func _initialize() -> void:
	await process_frame
	Game = load("res://scripts/game/game.gd")
	Router = root.get_node("Router")
	game = Game.new()
	game.setup({"mode": "endless", "seed": 424242})
	root.add_child(game)
	for i in 10:
		await physics_frame
	check(game.state == "ready", "game starts in ready state (waiting for first touch)")
	check(game.world.get_obstacles().size() > 0 or game.droplets.active_count() > 0, "world populated before start")
	var inp: Node = game.input
	var finger := Vector2(360, 1000)
	inp.inject_touch(0, true, finger)
	await physics_frame
	check(game.state == "running", "first touch starts the run")

	var t := 0.0
	var dt := 1.0 / 60.0
	var max_score := 0
	var saw_split := false
	var saw_merge := false
	var saw_dual := false
	var saw_squeeze_pinch := false
	var saw_double_tap_split := false
	var pause_ok := false
	var hits_seen := 0
	var death_slow_seen := false
	var squeeze_until := -1.0
	var next_split := 9.0
	var merge_at := -1.0
	var frames := 0
	while t < SIM_SECONDS and game.state != "results":
		await physics_frame
		frames += 1
		t += dt
		if game.state == "dying" and Engine.time_scale < 0.9:
			death_slow_seen = true
		if game.state != "running":
			continue
		var p: Node2D = game.player
		var a: Blob = p.a
		# --- steering: chase droplets ahead, otherwise a sine sweep
		var desired := Vector2(360.0 + 230.0 * sin(t * 0.8), 880.0 + 120.0 * sin(t * 1.7))
		var best := 1e9
		var offs: Vector2 = game.world.position
		for dp in game.droplets.get_positions():
			var s: Vector2 = dp + offs
			if s.y < a.center.y + 40.0 and s.y > a.center.y - 520.0:
				var d := s.distance_squared_to(a.center)
				if d < best:
					best = d
					desired = desired.lerp(s, 0.75)
		var tgt: Vector2 = p.targets[0]
		var step := (desired - tgt).limit_length(26.0)
		finger += step
		inp.inject_drag(0, finger)
		# --- split / merge cadence
		if t >= next_split and not p.is_split() and game.run.can_split() and p.can_split():
			inp.inject_split()
			next_split = t + 9.0
			merge_at = t + 2.5
		if merge_at > 0.0 and t >= merge_at:
			merge_at = -1.0
			if p.is_split():
				# exercise independent control first: second finger on the right half
				inp.inject_touch(1, true, Vector2(560, 1100))
				for k in 8:
					await physics_frame
					t += dt
					inp.inject_drag(1, Vector2(560 + k * 6, 1100))
				var mv_dual: bool = bool(inp.split_mode) and inp._drag_fingers().size() == 2
				saw_dual = saw_dual or mv_dual
				inp.inject_touch(1, false, Vector2(608, 1100))
				inp.inject_split()       # tap SPLIT again => merge
		if p.is_split():
			saw_split = true
		if game.run.merges > 0:
			saw_merge = true
		# --- squeeze via bot override every ~11 s
		if int(t) % 11 == 5 and squeeze_until < 0.0:
			squeeze_until = t + 1.2
			inp.set_bot_squeeze(true)
		if squeeze_until > 0.0 and t >= squeeze_until:
			squeeze_until = -1.0
			inp.set_bot_squeeze(false)
		# --- pinch-in squeeze once (two drag fingers moving together, not split)
		if not saw_squeeze_pinch and t > 24.0 and not p.is_split() and p.state == "single":
			inp.inject_touch(2, true, Vector2(200, 700))
			inp.inject_touch(3, true, Vector2(520, 700))
			for k in 6:
				await physics_frame
				t += dt
				inp.inject_drag(2, Vector2(200 + k * 22, 700))
				inp.inject_drag(3, Vector2(520 - k * 22, 700))
			saw_squeeze_pinch = bool(inp.squeeze_on)
			inp.inject_touch(2, false, Vector2(310, 700))
			inp.inject_touch(3, false, Vector2(410, 700))
		# --- double tap => split (once)
		if not saw_double_tap_split and t > 33.0 and game.run.can_split() and p.can_split():
			var before: int = game.run.splits
			inp.inject_touch(0, false, finger)
			await physics_frame
			t += dt
			inp.inject_touch(0, true, finger)
			await physics_frame
			t += dt
			inp.inject_touch(0, false, finger)
			await physics_frame
			t += dt
			inp.inject_touch(0, true, finger)
			saw_double_tap_split = game.run.splits == before + 1
			merge_at = t + 1.5
		# --- pause / resume once
		if not pause_ok and t > 40.0:
			inp.inject_pause()
			await physics_frame
			var paused_ok: bool = paused and game.is_paused()
			var sc_before: int = game.run.score()
			for k in 20:
				await physics_frame
			var frozen: bool = game.run.score() == sc_before
			game.resume()
			await physics_frame
			pause_ok = paused_ok and frozen and not paused
			t += dt * 21.0
		if game.run.hits > hits_seen:
			hits_seen = game.run.hits
		max_score = maxi(max_score, game.run.score())

	print("sim: t=%.1f frames=%d score=%d droplets=%d combo_best=%d splits=%d merges=%d hits=%d hp=%d state=%s level=%.2f" % [
		t, frames, max_score, game.run.droplets, game.run.best_combo, game.run.splits, game.run.merges, game.run.hits,
		game.run.hp, game.state, game.run.level()])
	check(max_score > 500, "score increases (max %d)" % max_score)
	check(game.run.droplets > 10, "droplets collected (%d)" % game.run.droplets)
	check(saw_split and game.run.splits >= 2, "splits happen (%d)" % game.run.splits)
	check(saw_merge, "merges happen (%d)" % game.run.merges)
	check(saw_dual, "two fingers drive split halves independently")
	check(saw_squeeze_pinch, "pinch-in squeezes")
	check(saw_double_tap_split, "double-tap splits")
	check(pause_ok, "pause freezes the run, resume continues")
	check(game.run.best_combo >= 3, "combos chain (best %d)" % game.run.best_combo)

	# force a death if the bot survived (still exercises the full death path)
	if game.state == "running":
		while game.state == "running":
			game.run.invuln = 0.0
			game._in_safe = false
			game._hit(game.player.a, "Test Hazard", game.player.a.center, Vector2.UP, false)
			await physics_frame
	check(hits_seen > 0 or game.run.hits > 0, "hits handled (%d)" % game.run.hits)
	check(game.state == "dying" or game.state == "results", "death sequence started")
	var slow_seen := death_slow_seen or Engine.time_scale < 0.9
	var waited := 0
	while game.state != "results" and waited < 300:
		await physics_frame
		await process_frame
		waited += 1
		slow_seen = slow_seen or Engine.time_scale < 0.9
	check(slow_seen, "death slow-motion")
	check(game.state == "results" and game.results.shown, "results panel shown after death")
	for i in 30:
		await process_frame
	check(is_equal_approx(Engine.time_scale, 1.0), "Engine.time_scale restored to 1.0 (%.2f)" % Engine.time_scale)
	check(not game.end_result.is_empty(), "Progress.end_run result stored")
	print("perf: avg game physics frame %.3f ms over %d frames" % [game.perf_avg_ms(), game._perf_frames])

	# play again -> Router.goto("game", same params)
	game.results.play_btn.activate()
	await process_frame
	check(Router.current_name == "game" and str(Router.current_params.get("mode", "")) == "endless", "Play Again routes to game with same params")
	if not is_instance_valid(Router.current) or Router.current == game:
		# stub router: emulate the screen swap
		var params: Dictionary = game.params
		game.queue_free()
		await process_frame
		game = Game.new()
		game.setup(params)
		root.add_child(game)
	else:
		game = Router.current
	for i in 5:
		await physics_frame
	game.input.inject_touch(0, true, Vector2(360, 1000))
	for i in 120:
		await physics_frame
	check(game.state == "running" and game.run.time > 1.0 and game.run.hp == game.run.max_hp, "restart gives a fresh running game")
	check(is_equal_approx(Engine.time_scale, 1.0) and not paused, "time scale / pause clean after restart")
	# back button: pause then resume
	check(game.on_back() and game.is_paused(), "on_back pauses")
	check(game.on_back() and not game.is_paused(), "on_back resumes")
	game.queue_free()
	await process_frame
	check(is_equal_approx(Engine.time_scale, 1.0), "time scale 1.0 after leaving the game")
	check(Input.use_accumulated_input, "accumulated input restored after leaving the game")
	await _skills_test()
	print("RESULT: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails > 0 else 0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


## White-box checks of the overhaul systems on a fresh endless run.
func _skills_test() -> void:
	var g: Node2D = Game.new()
	g.setup({"mode": "endless", "seed": 99, "theme": "candy"})
	root.add_child(g)
	await _frames(5)
	check(not Input.use_accumulated_input, "game disables accumulated input (every touch event applied)")
	g.input.inject_touch(0, true, Vector2(360, 1000))
	await _frames(30)
	check(g.state == "running", "skills: run started")
	var a: Blob = g.player.a
	# ---- near miss: brush a hazard, then leave it without a hit
	g.set_process(false)
	g.run.invuln = 0.0
	g.run.add_droplet("common", false)
	g.run.add_droplet("common", false)
	var combo0: int = g.run.combo
	var score0: int = g.run.score()
	var c: Vector2 = a.center
	g.cw.clear()
	g.cw.add_hazard(Geo.circle(c + Vector2(a.radius + 34.0, 0), 20.0), null)
	g._update_danger()
	g._check_rules(1.0 / 60.0)
	check(g.danger > 0.5, "danger rises next to a hazard (%.2f)" % g.danger)
	check(g.run.hp == g.run.max_hp, "brushing (not touching) doesn't hurt")
	g.cw.clear()
	g._update_danger()
	g._check_rules(1.0 / 60.0)
	check(g.run.near_misses == 1 and g.run.score() > score0, "near miss awarded on leaving the hazard (score %d -> %d)" % [score0, g.run.score()])
	check(g.run.combo == combo0 and g.run.fever > 0.0, "near miss keeps combo, feeds fever")
	check(g.hud.popups.active_count() > 0, "CLOSE! popup shown")
	# same hazard again right away: cooldown
	g.set_process(true)
	await _frames(70)
	check(g.hud.popups.active_count() == 0, "popups fly into the score and expire")
	# ---- dash: hold squeeze >= DASH_CHARGE_TIME, release
	g.dash_cooldown = 0.0
	g._in_sq_band = false
	g.input.set_bot_squeeze(true)
	await _frames(int(Tuning.DASH_CHARGE_TIME * 60.0) + 8)
	check(g.dash_charge >= 1.0, "holding squeeze charges the dash (%.2f)" % g.dash_charge)
	g.input.inject_drag(0, Vector2(360, 900))
	var d0: int = g.run.dashes
	g.input.set_bot_squeeze(false)
	await process_frame
	check(g.run.dashes == d0 + 1 and g.dash_cooldown > 0.0, "release launches a dash with cooldown")
	check(g.player.a.velocity.length() > 600.0, "dash bursts the blob (%.0f px/s)" % g.player.a.velocity.length())
	# quick tap squeeze -> no dash
	await _frames(int(Tuning.DASH_COOLDOWN * 60.0) + 5)
	g.input.set_bot_squeeze(true)
	await _frames(6)
	g.input.set_bot_squeeze(false)
	await process_frame
	check(g.run.dashes == d0 + 1, "a short squeeze never dashes")
	# ---- fever
	g.run.fever = Tuning.FEVER_MAX - 1.0
	var r: Dictionary = g.run.add_near_miss()
	if r.fever_full:
		g.start_fever()
	await _frames(3)
	check(g.run.fever_active(), "full meter starts fever")
	var slow := false
	for i in 30:
		await process_frame
		slow = slow or Engine.time_scale < 0.95
	check(slow, "fever start has a short slow-mo")
	await _frames(30)
	check(is_equal_approx(Engine.time_scale, 1.0), "slow-mo restored during fever (%.2f)" % Engine.time_scale)
	var hp0: int = g.run.hp
	g.run.invuln = 0.0
	g._in_safe = false
	g._hit(g.player.a, "Test", g.player.a.center, Vector2.UP, false)
	check(g.run.hp == hp0, "hazards don't hurt during fever")
	var drops0: float = g.run.drop_points
	g.run.add_droplet("common", false)
	check(g.run.drop_points - drops0 >= 29.0, "fever triples droplets")
	await _frames(int(Tuning.FEVER_TIME * 60.0) + 30)
	check(not g.run.fever_active(), "fever ends")
	# ---- zones
	var t0: String = g.current_zone_theme
	g.force_zone(1)
	await _frames(2)
	check(g.run.zone == 1 and g.current_zone_theme == g.zone_themes[1] and g.current_zone_theme != t0, "zone 2 switches theme (%s -> %s)" % [t0, g.current_zone_theme])
	check(g.background.theme_id == g.current_zone_theme, "background follows the zone theme")
	check(g.run.bonus_coins >= 10, "zone coin bonus")
	check(g.hud.banners.has_kind("zone"), "zone banner shown")
	var seen := {}
	for i in 10:
		seen[g.zone_theme(i)] = true
	check(seen.size() == 10 and g.zone_theme(0) == "candy", "zone order: equipped theme first, then every other theme")
	# ---- events
	g.announce_event("rush")
	check(g.event_state == "announce" and g.hud.banners.has_kind("event"), "event announced with a banner")
	await _frames(int(g.EVENT_ANNOUNCE * 60.0) + 5)
	check(g.event_state == "active" and g.event_id == "rush" and is_equal_approx(g.run.score_boost, 2.0), "rush starts after the countdown (x2 score)")
	await _frames(2)
	var sp: float = g.scroll_speed
	check(sp > Tuning.SCROLL_BASE * 1.2, "rush speeds up the scroll (%.0f)" % sp)
	g.start_event_now("chaser")
	check(g.event_id == "chaser" and g.event_state == "active", "chaser event starts")
	var cnt0: int = g.run.events
	for i in 3:
		g._on_collected("rare", g.player.a.center, Color.GOLD, g.player.a)
	check(g.event_state == "idle", "3 golden droplets make the chaser retreat")
	check(cnt0 >= 2, "events counted (%d)" % cnt0)
	await _frames(5)
	# ---- clutch: 10 s on the last heart
	g.run.hp = 1
	g.run.invuln = 0.0
	var cl0: int = g.run.clutches
	g._clutch_t = 9.9
	await _frames(20)
	check(g.run.clutches == cl0 + 1, "clutch bonus after 10 s on the last heart")
	g.run.hp = g.run.max_hp
	# ---- environmental reaction: impact bumps the solid (if obstacles support it)
	var Bumper := GDScript.new()
	Bumper.source_code = "extends RefCounted\nvar got := false\nfunc bump(_p: Vector2, _s: float) -> void:\n\tgot = true\n"
	Bumper.reload()
	var bm: RefCounted = Bumper.new()
	g.set_process(false)
	g.cw.clear()
	g.cw.add_solid(Geo.rect(Vector2(300, 600), Vector2(100, 100)), bm)
	g._on_impact(900.0, Vector2(300, 552), Vector2.UP, g.player.a)
	check(bm.got, "blob impact bumps the jelly it hit")
	g.set_process(true)
	# ---- quality setting
	var save: Node = root.get_node("Save")
	save.set_setting("quality", "low")
	check(Tuning.quality == 0 and not g.quality_auto, "quality setting 'low' pins Tuning.quality = 0")
	save.set_setting("quality", "auto")
	check(g.quality_auto, "quality 'auto' re-enables the scaler")
	Tuning.quality = 2
	g.queue_free()
	await _frames(2)
	check(is_equal_approx(Engine.time_scale, 1.0) and Input.use_accumulated_input, "clean exit after the skills test")
