extends SceneTree
## v1.2 power-up tests. godot --headless --path . --fixed-fps 60 -s res://tests/test_powerups.gd
## State machine (durations, upgrades, stacking / refresh, warning, clean end), each power-up's effect in a real
## game (magnet pulls, shield absorbs exactly N hits, double x2, giant size + smash, ghost passes walls but never
## leaves the playfield, slowtime x0.6 world), pickup spawning never overlaps obstacles across many seeds,
## situation weighting, micro goals.

## loaded at runtime (not preload) so autoload singletons referenced by these scripts are registered first
var Powerups: GDScript
var PowerupField: GDScript
var RunState: GDScript

var fails := 0
var game: Node2D


class FakeHazard:
	extends Node2D
	var smashed := 0
	var display_name := "Fake"

	func smash(_p: Vector2) -> bool:
		smashed += 1
		return true


func check(cond: bool, name: String, info: String = "") -> void:
	if cond:
		print("PASS ", name, "  ", info)
	else:
		print("FAIL ", name, "  ", info)
		fails += 1


func _initialize() -> void:
	await process_frame
	Powerups = load("res://scripts/game/powerups.gd")
	PowerupField = load("res://scripts/game/powerup_field.gd")
	RunState = load("res://scripts/game/run_state.gd")
	_test_state()
	_test_weights()
	_test_run_state_double()
	await _test_game()
	await _test_spawn_overlap()
	print("RESULT: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(0 if fails == 0 else 1)


# ====================================================================== state machine

func _test_state() -> void:
	check(is_equal_approx(Powerups.duration("magnet", 0), 8.0) and is_equal_approx(Powerups.duration("shield", 0), 15.0)
		and is_equal_approx(Powerups.duration("double", 0), 10.0) and is_equal_approx(Powerups.duration("giant", 0), 6.0)
		and is_equal_approx(Powerups.duration("ghost", 0), 5.0) and is_equal_approx(Powerups.duration("slowtime", 0), 6.0),
		"base_durations")
	check(is_equal_approx(Powerups.duration("magnet", 5), 8.0 * 1.75) and is_equal_approx(Powerups.duration("ghost", 2), 5.0 * 1.3)
		and is_equal_approx(Powerups.duration("giant", 9), 6.0 * 1.75), "upgrade_durations_x(1+0.15*lvl)_clamped")
	var hits: Array = []
	for l in 6:
		hits.append(Powerups.shield_hits(l))
	check(hits == [1, 1, 1, 2, 2, 3], "shield_hits_per_level", str(hits))
	var lv = Powerups.upgrade_level("magnet")
	var pr := root.get_node_or_null("Progress")
	var expect = 0
	if pr != null and pr.has_method("powerup_level"):
		expect = clampi(int(pr.call("powerup_level", "magnet")), 0, 5)
	check(lv == expect, "upgrade_level_guarded", "lvl %d" % lv)

	var p: Node = Powerups.new()
	var log := []
	p.started.connect(func(id: String) -> void: log.append("s:" + id))
	p.ended.connect(func(id: String) -> void: log.append("e:" + id))
	p.ending.connect(func(id: String) -> void: log.append("w:" + id))
	p.refreshed.connect(func(id: String) -> void: log.append("r:" + id))
	check(p.activate("magnet", 0) and p.is_active("magnet") and is_equal_approx(p.time_left("magnet"), 8.0), "activate_magnet")
	check(not p.activate("bogus", 0) and not p.is_active("bogus"), "unknown_id_ignored")
	var warn_at := -1.0
	var t := 0.0
	for i in 600:
		p.tick(1.0 / 60.0)
		t += 1.0 / 60.0
		if warn_at < 0.0 and log.has("w:magnet"):
			warn_at = t
		if not p.is_active("magnet"):
			break
	check(absf(t - 8.0) < 0.05 and log == ["s:magnet", "w:magnet", "e:magnet"], "magnet_runs_8s_with_warning", "ended at %.2f s, log %s" % [t, str(log)])
	check(absf(warn_at - (8.0 - Tuning.POWERUP_WARN)) < 0.05, "ending_warning_1.5s_before", "warn at %.2f" % warn_at)
	# refresh + stacking
	log.clear()
	p.activate("double", 0)
	for i in 420:
		p.tick(1.0 / 60.0)
	p.activate("giant", 0)
	var fresh: bool = not p.activate("double", 0)
	check(fresh and is_equal_approx(p.time_left("double"), 10.0) and p.is_active("giant") and log.count("s:double") == 1
		and log.has("r:double"), "refresh_resets_timer_and_stacks", str(log))
	check(p.active_ids().size() == 2 and is_equal_approx(p.score_mult(), 2.0) and is_equal_approx(p.size_mult(), 1.6), "stack_effects")
	# a level-3 activation lasts longer
	p.activate("ghost", 3)
	check(is_equal_approx(p.time_left("ghost"), 5.0 * 1.45), "activate_with_upgrade_level")
	# slowtime world scale ramps to 0.6 then back to 1
	p.activate("slowtime", 0)
	for i in 120:
		p.tick(1.0 / 60.0)
	check(absf(p.world_scale - 0.6) < 0.01, "slowtime_world_scale_0.6", "%.3f" % p.world_scale)
	for i in 300:
		p.tick(1.0 / 60.0)
	check(not p.is_active("slowtime") and absf(p.world_scale - 1.0) < 0.02, "slowtime_world_scale_back_to_1", "%.3f" % p.world_scale)
	# shield hit accounting (state only)
	p.activate("shield", 5)
	var absorbed = 0
	for i in 5:
		if p.use_shield():
			absorbed += 1
	check(absorbed == 3 and not p.is_active("shield"), "shield_lvl5_absorbs_exactly_3", "%d" % absorbed)
	p.end_all()
	check(not p.any_active() and p.world_scale == 1.0, "end_all_clears")
	p.free()


func _test_weights() -> void:
	var f: Node2D = PowerupField.new()
	f.setup(5)
	var n := 3000
	var hurt := 0
	var healthy := 0
	for i in n:
		f.last_id = ""
		if f.choose_id({"hp": 1, "max_hp": 3}) == "shield":
			hurt += 1
		f.last_id = ""
		if f.choose_id({"hp": 3, "max_hp": 3}) == "shield":
			healthy += 1
	check(hurt > healthy * 2, "shield_weighted_up_when_hurt", "hp1 %d vs hp3 %d of %d" % [hurt, healthy, n])
	var seen := {}
	for i in 600:
		seen[f.choose_id({})] = true
	check(seen.size() == 6, "all_six_power_ups_spawn", str(seen.keys()))
	var rain := 0
	var calm := 0
	for i in n:
		f.last_id = ""
		if f.choose_id({"event": "droplet_rain", "droplets": 40}) == "magnet":
			rain += 1
		f.last_id = ""
		if f.choose_id({}) == "magnet":
			calm += 1
	check(rain > calm * 1.4, "magnet_weighted_up_in_droplet_rain", "%d vs %d" % [rain, calm])
	f.free()


func _test_run_state_double() -> void:
	var a: RefCounted = RunState.new()
	var b: RefCounted = RunState.new()
	b.pw_mult = 2.0
	var ra: Dictionary = a.add_droplet("common", false)
	var rb: Dictionary = b.add_droplet("common", false)
	check(int(rb.points) == int(ra.points) * 2 and is_equal_approx(float(rb.energy), float(ra.energy) * 2.0)
		and is_equal_approx(b.coins_f, a.coins_f * 2.0), "double_x2_droplet_points_energy_coins")
	var na: Dictionary = a.add_near_miss()
	var nb: Dictionary = b.add_near_miss()
	check(int(nb.points) == int(na.points) * 2, "double_x2_bonus_points")
	a.tick(1.0, 200.0, true)
	b.tick(1.0, 200.0, true)
	check(b.score() > a.score() and b.to_run_dict().has("powerups"), "double_x2_distance_score")


# ====================================================================== game integration

func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _new_game(seed_v: int) -> void:
	if game != null and is_instance_valid(game):
		game.queue_free()
		await process_frame
	var gs: GDScript = load("res://scripts/game/game.gd")
	if gs == null or not gs.can_instantiate():
		check(false, "game_script_loads")
		return
	game = gs.new()
	game.setup({"mode": "endless", "seed": seed_v, "theme": "candy"})
	root.add_child(game)
	await _frames(5)
	game.input.inject_touch(0, true, Vector2(360, 1000))
	await _frames(2)


func _test_game() -> void:
	await _new_game(4242)
	if game == null:
		return
	check(game.state == "running" and game.powerups != null and game.pw_field != null and game.pw_hud != null, "game_wires_power_ups")
	var pw: Node = game.powerups
	var blob: Blob = game.player.a
	# ---------------- magnet: droplets just outside the normal pull radius get pulled in
	var collected_plain = await _ring_pickups(false)
	var collected_mag = await _ring_pickups(true)
	check(collected_mag >= 7 and collected_mag > collected_plain + 4, "magnet_pulls_droplets", "plain %d vs magnet %d of 8" % [collected_plain, collected_mag])
	var tracked = -1
	var pr := root.get_node_or_null("Progress")
	if pr != null and "_run" in pr:
		tracked = int((pr.get("_run") as Dictionary).get("powerup", 0))
	check(int(game.run.powerups) >= 1 and tracked != 0, "pickup_counts_and_tracks_powerup", "run %d tracked %d" % [int(game.run.powerups), tracked])
	pw.end_all()
	# ---------------- double
	game.grant_powerup("double")
	await _frames(2)
	check(is_equal_approx(float(game.run.pw_mult), 2.0) and is_equal_approx(float(game.run.gain_mult()), float(game.run.streak_mult()) * 2.0), "double_sets_x2")
	pw.end("double")
	await _frames(1)
	check(is_equal_approx(float(game.run.pw_mult), 1.0), "double_ends")
	# ---------------- shield: absorbs exactly one hit at level 0, then hits hurt again
	for lvl in [0, 3, 5]:
		game.run.hp = 3
		game.run.invuln = 0.0
		pw.activate("shield", lvl)
		var absorbed = 0
		for k in 4:
			game.run.invuln = 0.0
			game._in_safe = false
			var hp0: int = int(game.run.hp)
			game._hit(blob, "Test", blob.center, Vector2.DOWN, false)
			if int(game.run.hp) == hp0:
				absorbed += 1
			else:
				break
		var want: int = Powerups.shield_hits(lvl)
		check(absorbed == want and not pw.is_active("shield") and int(game.run.hp) == 2, "shield_lvl%d_absorbs_exactly_%d" % [lvl, want],
			"absorbed %d, hp %d" % [absorbed, int(game.run.hp)])
		await _frames(1)
	game.run.hp = 3
	# absorbed hit grants a short grace (no instant re-hit)
	pw.activate("shield", 0)
	game.run.invuln = 0.0
	game._hit(blob, "Test", blob.center, Vector2.DOWN, false)
	check(float(game.run.invuln) > 0.5 and int(game.run.hp) == 3, "shield_break_grace")
	pw.end_all()
	game.run.invuln = 0.0
	# ---------------- giant: x1.6 body, hazards touched are smashed and never hurt
	var r0: float = blob.radius
	game.grant_powerup("giant")
	await _frames(45)
	check(absf(blob.radius / r0 - 1.6) < 0.04, "giant_blob_x1.6", "r %.1f -> %.1f" % [r0, blob.radius])
	var fh := FakeHazard.new()
	game.add_child(fh)
	var sm0 = int(game.run.smashes)
	var handled: bool = pw.hazard_touch(fh, blob.center, blob)
	check(handled and fh.smashed == 1 and int(game.run.smashes) == sm0 + 1, "giant_smashes_touched_hazard")
	game.run.invuln = 0.0
	game.run.hp = 3
	game._hit(blob, "Crushed", blob.center, Vector2.UP, true)
	await _frames(1)
	check(int(game.run.hp) == 3, "giant_crush_respawns_without_damage")
	check(pw.blocks_near_miss() and pw.smashes_breakables(), "giant_flags")
	pw.end("giant")
	await _frames(60)
	check(absf(blob.radius - r0) < 0.5, "giant_ends_back_to_normal", "r %.1f" % blob.radius)
	# ---------------- ghost: hazards ignored, blob ignores solids, can't leave the playfield
	game.grant_powerup("ghost")
	await _frames(2)
	check(bool(blob.is_ghost()) and pw.hazard_touch(fh, blob.center, blob) and fh.smashed == 1, "ghost_ignores_hazards")
	var view: Vector2 = game.view
	var top: float = view.y * Tuning.TOP_MARGIN_FRAC
	var inside = true
	var finger := Vector2(360, 1000)
	for k in 160:
		var dirs := [Vector2(-60, 0), Vector2(0, -60), Vector2(60, 0), Vector2(0, 60)]
		finger += dirs[(k / 40) % 4]
		game.input.inject_drag(0, finger)
		await process_frame
		game.run.hp = 3
		if pw.time_left("ghost") < 2.0:
			pw.activate("ghost", 0)
		for bl in game.player.get_blobs():
			var c: Vector2 = (bl as Blob).center
			if c.x < 0.0 or c.x > view.x or c.y < top - 1.0 or c.y > view.y:
				inside = false
	check(inside and game.state == "running", "ghost_cannot_exit_level_bounds", "view %s centre %s" % [str(view), str(blob.center)])
	# ghost lingers while still inside a solid, then grants a short grace
	var cw: CollisionWorld = game.cw
	pw._left["ghost"] = 0.01
	cw.add_solid(Geo.rect(blob.center, Vector2(400, 400)))
	pw.tick(1.0 / 60.0)
	check(pw.is_active("ghost"), "ghost_holds_inside_solid")
	cw.clear()
	pw.tick(1.0 / 60.0)
	await _frames(1)
	check(not pw.is_active("ghost") and float(game.run.invuln) > 0.0 and not bool(blob.is_ghost()), "ghost_ends_when_clear")
	fh.queue_free()
	game.run.invuln = 0.0
	# ---------------- slowtime: world x0.6, blob unaffected
	game.run.time = 40.0
	await _frames(30)
	var s0: float = game.scroll
	await _frames(60)
	var v_norm: float = game.scroll - s0
	var obs_t0 = _obstacle_clock()
	await _frames(30)
	var obs_norm = _obstacle_clock() - obs_t0
	game.grant_powerup("slowtime")
	await _frames(60)
	s0 = game.scroll
	await _frames(60)
	var v_slow: float = game.scroll - s0
	obs_t0 = _obstacle_clock()
	await _frames(30)
	var obs_slow = _obstacle_clock() - obs_t0
	check(absf(v_slow / v_norm - 0.6) < 0.06, "slowtime_scroll_x0.6", "%.0f -> %.0f px/s" % [v_norm, v_slow])
	check(obs_norm > 0.0 and absf(obs_slow / obs_norm - 0.6) < 0.05, "slowtime_obstacle_clocks_x0.6", "%.3f" % (obs_slow / maxf(obs_norm, 0.0001)))
	# blob responds at full speed: a 200 px drag is followed as quickly as without slowtime
	var c0: Vector2 = blob.center
	finger = Vector2(360, 1000)
	game.input.inject_touch(0, false, finger)
	await _frames(2)
	game.input.inject_touch(0, true, finger)
	game.player.targets[0] = c0
	game.input.inject_drag(0, finger + Vector2(-200, 0))
	await _frames(12)
	var moved: float = c0.x - blob.center.x
	check(moved > 150.0, "slowtime_blob_unaffected", "moved %.0f px in 0.2 s" % moved)
	# ---------------- pause freezes timers
	game.grant_powerup("magnet")
	await _frames(2)
	var left0: float = pw.time_left("magnet")
	game.pause()
	await _frames(30)
	check(absf(pw.time_left("magnet") - left0) < 0.001, "pause_freezes_power_ups")
	game.resume()
	await _frames(2)
	# ---------------- HUD chips
	check(game.pw_hud.chips.size() >= 2, "hud_chips_for_active", "%d chips" % game.pw_hud.chips.size())
	# ---------------- micro goal pays fever charge
	pw.end_all()
	game.run.fever = 0.0
	game.run.fever_time = 0.0
	pw._goal_next = 0.0
	await _frames(2)
	var had_goal: bool = not pw.goal.is_empty()
	if had_goal:
		var st = str(pw.goal.stat)
		game.run.set(st, int(game.run.get(st)) + 50)
	await _frames(2)
	check(had_goal and pw.goal.is_empty() and float(game.run.fever) >= Powerups.GOAL_FEVER - 0.1 and int(game.run.goals_done) == 1,
		"micro_goal_rewards_fever", "fever %.1f" % float(game.run.fever))
	# ---------------- death ends everything cleanly
	for id in Powerups.IDS:
		game.grant_powerup(id)
	await _frames(20)
	pw.end("shield")
	pw.end("giant")
	pw.end("ghost")
	game.grant_powerup("double")
	game.run.hp = 1
	game.run.invuln = 0.0    # ending ghost / giant grants a short grace; clear it so the hit lands
	game._in_safe = false
	game._hit(blob, "Test", blob.center, Vector2.DOWN, false)
	await _frames(3)
	print("  death: state %s active %s pw_mult %.2f ws %.2f ghost %s size %.2f hp %d" % [game.state, str(pw.active_ids()), float(game.run.pw_mult),
		float(pw.world_scale), str(blob.is_ghost()), blob.get_size_mult(), int(game.run.hp)])
	check(game.state == "dying" and not pw.any_active() and is_equal_approx(float(game.run.pw_mult), 1.0)
		and is_equal_approx(float(pw.world_scale), 1.0) and not bool(blob.is_ghost()) and blob.get_size_mult() == 1.0,
		"death_ends_all_power_ups")
	for i in 120:
		await process_frame
		if game.state == "results":
			break
	check(game.state == "results" and is_equal_approx(Engine.time_scale, 1.0), "results_after_death")
	game.queue_free()
	game = null
	await _frames(2)


func _obstacle_clock() -> float:
	var s := 0.0
	for o in game.world.get_obstacles():
		s += float(o.t)
	return s / maxf(1.0, float(game.world.get_obstacles().size()))


## 8 droplets in a ring 185 px around the resting blob (outside the normal 120 px drift radius).
func _ring_pickups(magnet: bool) -> int:
	var blob: Blob = game.player.a
	game.powerups.end_all()
	game.run.hp = 3
	game.droplets.clear()
	if magnet:
		game.grant_powerup("magnet")
	await _frames(2)
	var c: Vector2 = blob.center
	var d0 = int(game.run.droplets)
	for k in 8:
		var a := TAU * float(k) / 8.0
		game.droplets.spawn("common", c + Vector2(cos(a), sin(a)) * 185.0 - game.world.position)
	await _frames(40)
	return int(game.run.droplets) - d0


# ====================================================================== spawn placement

## Many seeds x long scrolls: every spawned bubble is in free space at spawn and never overlaps a solid /
## hazard while it is on screen (checked against the live collision shapes every frame).
func _test_spawn_overlap() -> void:
	var seeds := 24
	var spawned := 0
	var failed_spawns := 0
	var worst := INF
	var bad := 0
	var entries := 0
	var view := Rect2(0, 0, 720, 1280)
	var t0 := Time.get_ticks_msec()
	for si in seeds:
		var world := LevelGenerator.new()
		root.add_child(world)
		world.setup(1000 + si * 7919, ["candy", "ocean", "neon", "lava"][si % 4], "none")
		var f: Node2D = PowerupField.new()
		root.add_child(f)
		f.setup(si)
		var cw := CollisionWorld.new()
		cw.bounds = view
		var scroll := 0.0
		var time := 0.0
		var next := 4.0
		var dt := 1.0 / 30.0
		for fr in int(110.0 / dt):
			time += dt
			var lvl = minf(time / Tuning.LEVEL_SECONDS * 1.6, float(Tuning.MAX_LEVEL))
			var sp = minf(Tuning.SCROLL_BASE + Tuning.SCROLL_PER_LEVEL * lvl, Tuning.SCROLL_MAX)
			scroll += sp * dt
			world.position.y = scroll
			world.update_world(dt, scroll, sp, lvl, view, time < Tuning.GRACE_SECONDS)
			f.update_field(dt, scroll, time, [], view, world, false)
			if time >= next:
				if f.spawn_now(world, view, {}) != "":
					spawned += 1
					next = time + 1.6
				else:
					failed_spawns += 1
					next = time + 0.5
			cw.clear()
			world.register_collisions(cw, view)
			for pk in f.pickups:
				var c: Vector2 = f.screen_pos(pk)
				if c.y < -PowerupField.RADIUS or c.y > view.end.y + PowerupField.RADIUS:
					continue
				for e in cw.solids + cw.hazards:
					var o: Object = e.obstacle
					if o != null and "kind" in o and str(o.get("kind")) == "chaser":
						continue
					entries += 1
					var d = Geo.sdf(c, e.shape)
					worst = minf(worst, d)
					if d < PowerupField.RADIUS + 2.0:
						bad += 1
		world.queue_free()
		f.queue_free()
		await process_frame
	check(spawned > seeds * 20 and bad == 0, "spawn_never_overlaps_obstacles",
		"%d seeds, %d bubbles, %d no-room retries, closest surface %.1f px (bubble r %.0f), %d bad frames, %d shape checks, %d ms" % [
		seeds, spawned, failed_spawns, worst, PowerupField.RADIUS, bad, entries, Time.get_ticks_msec() - t0])
