extends SceneTree
## Fever cost isolation inside the real game: keeps fever alive and toggles each fever consumer off in turn.
## timeout 300 xvfb-run -a -s "-screen 0 720x1280x24" godot --path . --rendering-driver opengl3 --resolution 720x1280 --fixed-fps 60 -s res://tests/shot_fx_fever_prof.gd -- [theme]

var game: Node2D
var t := 0.0
var keep_fever := false
var aura_calls := 0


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
	game.run.time = 150.0
	for i in 60:
		await _frame()
	await _measure("late_ref", 3.0)
	game.start_fever()
	keep_fever = true
	for i in 90:
		await _frame()
	await _measure("fever", 3.0)
	var bg: Node = game.get_node_or_null("GameBackground")
	var ov: Node = game.get_node_or_null("ScreenOverlay")
	var fx: Node = game.fx
	bg.call("set_fever", false)
	for i in 90:
		await _frame()
	await _measure("fever_bg_off", 3.0)
	bg.call("set_fever", true)
	ov.call("set_fever", 0.0)
	for i in 90:
		await _frame()
	await _measure("fever_ov_off", 3.0)
	ov.call("set_fever", 1.0)
	fx.visible = false
	fx.set_process(false)
	await _measure("fever_fx_off", 3.0)
	fx.visible = true
	fx.set_process(true)
	for bl in [game.player.a, game.player.b]:
		bl.call("set_fever", false)
	game._cap["blob_fever"] = false
	for i in 60:
		await _frame()
	await _measure("fever_blob_off", 3.0)
	game._cap["blob_fever"] = true
	print("FEVERPROF DONE")
	quit()


func _frame() -> void:
	await process_frame
	_bot()


func _measure(label: String, seconds: float) -> void:
	var n := int(seconds * 60)
	var wall := 0.0
	var proc := 0.0
	var dc := 0.0
	var last := Time.get_ticks_usec()
	var parts := 0.0
	for i in n:
		await _frame()
		var now := Time.get_ticks_usec()
		wall += (now - last) / 1000.0
		last = now
		proc += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
		dc += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		if game.fx.has_method("particle_count"):
			parts += float(game.fx.call("particle_count"))
	print("FEVERPROF %-16s wall=%.2fms process=%.2fms drawcalls=%.0f fx_live=%.0f" % [label, wall / n, proc / n, dc / n, parts / n])


func _bot() -> void:
	t += 1.0 / 60.0
	if game.state != "running":
		return
	game.run.hp = 3
	if keep_fever:
		game.run.fever_time = 5.0
	game.input.inject_drag(0, Vector2(6.0 * cos(t * 0.9), 3.0 * sin(t * 1.7)))
