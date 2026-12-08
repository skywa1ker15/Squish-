extends SceneTree
## Frame-pacing checks: the simulation runs in _process with delta clamped to 1/30, so game time, scroll and
## drag response must be identical (within tolerance) at 30 / 60 / 120 fps, and a long frame must slow the game
## instead of tunnelling. Run once per rate:
##   godot --headless --path . --fixed-fps 30  -s res://tests/test_game_pacing.gd
##   godot --headless --path . --fixed-fps 60  -s res://tests/test_game_pacing.gd
##   godot --headless --path . --fixed-fps 120 -s res://tests/test_game_pacing.gd

var fails := 0


func check(cond: bool, msg: String) -> void:
	print(("PASS " if cond else "FAIL ") + msg)
	if not cond:
		fails += 1


## Reference scroll distance for the game's ramp/difficulty formula integrated with a fine step.
func _expected_distance(seconds: float) -> float:
	var h := 1.0 / 1000.0
	var t := 0.0
	var ramp := 0.0
	var dist := 0.0
	var game_t := 0.0
	while t < seconds - h * 0.5:
		ramp = minf(1.0, ramp + h / 1.4)
		var lvl := minf(game_t / Tuning.LEVEL_SECONDS, float(Tuning.MAX_LEVEL))
		var target := minf(Tuning.SCROLL_BASE + Tuning.SCROLL_PER_LEVEL * lvl, Tuning.SCROLL_MAX)
		dist += target * smoothstep(0.0, 1.0, ramp) * h
		game_t += h
		t += h
	return dist


func _initialize() -> void:
	await process_frame
	await process_frame
	var dt := get_root().get_process_delta_time()
	var fps := int(round(1.0 / maxf(dt, 0.0001)))
	print("pacing test at %d fps (dt %.4f)" % [fps, dt])
	var Game: GDScript = load("res://scripts/game/game.gd")
	var g: Node2D = Game.new()
	g.setup({"mode": "endless", "seed": 4242, "theme": "candy"})
	root.add_child(g)
	for i in 3:
		await process_frame
	check(not Input.use_accumulated_input, "accumulated input off while the game runs")
	var a: Blob = g.player.a
	var x0 := a.center.x
	g.input.inject_touch(0, true, Vector2(360, 1000))
	await process_frame
	check(g.state == "running", "first touch starts the run")
	# drag 160 px right in one event: the blob must follow within ~0.35 s at any rate
	g.input.inject_drag(0, Vector2(520, 1000))
	var frames := int(round(0.35 / dt))
	for i in frames:
		g.run.hp = g.run.max_hp
		g.run.invuln = 1.0
		await process_frame
	var moved := a.center.x - x0
	check(moved > 110.0 and moved < 200.0, "drag response at %d fps: moved %.0f px in 0.35 s" % [fps, moved])
	# 3 s of play: run clock and scroll match real time / the reference integral
	var t0: float = g.run.time
	var d0: float = g.run.distance
	frames = int(round(3.0 / dt))
	for i in frames:
		g.run.hp = g.run.max_hp
		g.run.invuln = 1.0
		await process_frame
	var played: float = g.run.time - t0
	check(absf(played - 3.0) < 0.05, "run clock advances 3.0 s in 3 s of frames (%.3f)" % played)
	var exp_d := _expected_distance(t0 + 3.0) - _expected_distance(t0)
	var got_d: float = g.run.distance - d0
	check(absf(got_d - exp_d) / exp_d < 0.03, "scroll distance matches the formula at %d fps (%.0f vs %.0f px)" % [fps, got_d, exp_d])
	# a 250 ms hitch advances the simulation by at most 1/30 s (no tunnelling through obstacles)
	var t1: float = g.run.time
	g._process(0.25)
	check(g.run.time - t1 <= 1.0 / 30.0 + 0.0001, "long frame clamped to 1/30 s (%.4f)" % (g.run.time - t1))
	check(is_equal_approx(Engine.time_scale, 1.0), "time scale 1.0")
	g.queue_free()
	await process_frame
	await process_frame
	check(Input.use_accumulated_input, "accumulated input restored on exit")
	print("RESULT: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails > 0 else 0)
