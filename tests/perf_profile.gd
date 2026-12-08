extends SceneTree
## Frame profiler. xvfb-run -a -s "-screen 0 720x1280x24" godot --path . --rendering-driver opengl3 --resolution 720x1280 \
##   --fixed-fps 60 -s res://tests/perf_profile.gd -- <theme>
## Prints per-phase averages of wall frame time, script process/physics time, the game module's own pipeline
## cost (game.perf_avg_ms, now run from _process), draw calls, object count. Quality is pinned to high (2) for
## the comparable phases; the last phase lets the auto-scaler run.

var game: Node2D
var t := 0.0


func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var theme := args[0] if args.size() > 0 else "candy"
	game = load("res://scripts/game/game.gd").new()
	game.setup({"mode": "endless", "seed": 77, "theme": theme})
	root.add_child(game)
	if "quality_auto" in game:
		game.quality_auto = false
	Tuning.quality = 2
	for i in 30:
		await process_frame
	game.input.inject_touch(0, true, Vector2(360, 1000))
	await _measure("early", 8.0)
	game.run.time = 150.0
	await _measure("late", 10.0)
	game.run.energy = 100.0
	game.player.cooldown = 0.0
	game.input.inject_split()
	await _measure("split", 5.0)
	# fever (+ split still active for the first seconds)
	if game.has_method("start_fever"):
		game.start_fever()
		await _measure("fever", 5.0)
	# run event
	if game.has_method("start_event_now"):
		game.start_event_now("droplet_rain")
		await _measure("event_rain", 5.0)
		game.start_event_now("chaser")
		await _measure("event_chaser", 5.0)
	# zone change hitch
	if game.has_method("force_zone"):
		game.force_zone(1)
		await _measure("zone_change", 3.0)
	var hud: Node = game.get_node_or_null("HUD")
	if hud:
		hud.visible = false
		for c in hud.get_children():
			if c is CanvasItem:
				c.visible = false
	await _measure("late_no_hud", 4.0)
	if hud:
		hud.visible = true
		for c in hud.get_children():
			if c is CanvasItem:
				c.visible = true
	var bg: Node = game.get_node_or_null("GameBackground")
	if bg:
		bg.visible = false
		for c in bg.get_children():
			if c is CanvasItem:
				c.visible = false
	await _measure("late_no_bg", 4.0)
	if bg:
		bg.visible = true
		for c in bg.get_children():
			if c is CanvasItem:
				c.visible = true
	var ov: Node = game.get_node_or_null("ScreenOverlay")
	if ov:
		for c in ov.get_children():
			if c is CanvasItem:
				c.visible = false
	await _measure("late_no_overlay", 4.0)
	if ov:
		for c in ov.get_children():
			if c is CanvasItem:
				c.visible = true
	if "quality_auto" in game:
		game.quality_auto = true
		await _measure("auto_quality", 8.0)
		print("PERF auto quality settled at %d" % Tuning.quality)
	print("PERF DONE")
	quit()


func _measure(label: String, seconds: float) -> void:
	var n := int(seconds * 60)
	var wall := 0.0
	var proc := 0.0
	var phys := 0.0
	var dc := 0.0
	var worst := 0.0
	var last := Time.get_ticks_usec()
	if "_perf_us" in game:
		game._perf_us = 0
		game._perf_frames = 0
	for i in n:
		await process_frame
		_bot()
		var now := Time.get_ticks_usec()
		var w := (now - last) / 1000.0
		last = now
		wall += w
		worst = maxf(worst, w)
		proc += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
		phys += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		dc += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	var sim := 0.0
	if game.has_method("perf_avg_ms"):
		sim = game.perf_avg_ms()
	print("PERF %-16s wall=%.2fms worst=%.1fms process=%.2fms physics=%.2fms game_sim=%.2fms drawcalls=%.0f objects=%d nodes=%d q=%d" % [
		label, wall / n, worst, proc / n, phys / n, sim, dc / n,
		Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Tuning.quality])
	if game.has_method("perf_breakdown"):
		print("PERF   breakdown ", game.perf_breakdown())


func _bot() -> void:
	t += 1.0 / 60.0
	if game.state != "running":
		return
	game.run.hp = 3
	game.input.inject_drag(0, Vector2(6.0 * cos(t * 0.9), 3.0 * sin(t * 1.7)))
