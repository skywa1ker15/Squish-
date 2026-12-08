extends SceneTree
## Screenshots of the game screen: ready (hand hint), gameplay HUD, split, pause, results.
## xvfb-run -a -s "-screen 0 720x1280x24" godot --path . --rendering-driver opengl3 --resolution 720x1280 \
##   --fixed-fps 60 -s res://tests/shot_game.gd [-- <theme> <prefix>]

const OUT := "/tmp/claude-0/s/876931534889/scratchpad/"

var game: Node2D
var finger := Vector2(360, 1000)
var t := 0.0


func shot(name: String) -> void:
	await process_frame
	var img := root.get_texture().get_image()
	img.save_png(OUT + name + ".png")
	print("saved ", OUT + name + ".png")


func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var theme := args[0] if args.size() > 0 else "candy"
	var prefix := args[1] if args.size() > 1 else "game"
	var Game: GDScript = load("res://scripts/game/game.gd")
	game = Game.new()
	game.setup({"mode": "daily" if prefix.contains("daily") else "endless", "seed": 77, "theme": theme})
	root.add_child(game)
	for i in 40:
		await process_frame
	await shot(prefix + "_1_ready")
	game.input.inject_touch(0, true, finger)
	await _play(14.0)
	await shot(prefix + "_2_play")
	if prefix.contains("late"):
		await _play(40.0)
		game.run.hp = mini(game.run.hp, 2)
		await _play(0.5)
		await shot(prefix + "_2b_late")
	# split
	game.run.energy = 100.0
	game.player.cooldown = 0.0
	game.input.inject_split()
	await _play(0.9)
	await shot(prefix + "_3_split")
	await _play(3.0)
	# a hint + banner
	game.hud.hint("Pinch or hold SQUEEZE!", "squeeze", Color("3fd8b4"))
	game.hud.banner("COMBO 25!", "x3.5 multiplier", Color("ff7a59"), "combo")
	game.input.set_bot_squeeze(true)
	await _play(0.35)
	await shot(prefix + "_4_hint")
	game.input.set_bot_squeeze(false)
	game.hud.banner("NEW!", "Saw Spiral", Color("ff6fa8"), "new")
	await _play(0.5)
	await shot(prefix + "_4b_new")
	# overhaul moments: near-miss popup, dash charge, fever, zone banner, event countdown / chip
	game.run.combo = 12
	game.run.combo_timer = 1.5
	game.run.fever = 62.0
	game.run.streak_time = 50.0
	game.hud.popup(game.player.a.center + Vector2(60, -40), "CLOSE!", "+40", Color("5ab8ff"))
	await _play(0.22)
	await shot(prefix + "_8_near_miss")
	game.dash_cooldown = 0.0
	game.input.set_bot_squeeze(true)
	await _play(0.5)
	await shot(prefix + "_9_dash_charge")
	game.input.set_bot_squeeze(false)
	await _play(0.12)
	await shot(prefix + "_9b_dash")
	await _play(0.8)
	game.start_fever()
	await _play(0.7)
	await shot(prefix + "_10_fever")
	await _play(2.0)
	await shot(prefix + "_10b_fever_mid")
	game.force_zone(1)
	await _play(0.6)
	await shot(prefix + "_11_zone")
	await _play(3.0)
	game.announce_event("chaser")
	await _play(0.7)
	await shot(prefix + "_12_event_announce")
	await _play(2.4)
	await shot(prefix + "_12b_event_active")
	game.pause()
	for i in 30:
		await process_frame
	await shot(prefix + "_5_pause")
	game.resume()
	for i in 10:
		await process_frame
	# results with rewards
	Engine.time_scale = 1.0
	game.run.invuln = 0.0
	game.run.hp = 1
	game._in_safe = false
	game._hit(game.player.a, "Spinning Saw", game.player.a.center, Vector2.UP, false)
	for i in 30:
		await process_frame
	await shot(prefix + "_6_death")
	while game.state != "results":
		await process_frame
	game.end_result["new_best"] = true
	game.end_result["missions"] = [{"desc": "Collect 150 droplets in one run", "reward": 60}, {"desc": "Split 5 times", "reward": 40}]
	game.end_result["achievements"] = [{"name": "Combo Master"}]
	game.end_result["unlocks"] = [{"kind": "skin", "id": "mint"}]
	if prefix.contains("nobest"):
		game.end_result["new_best"] = false
		game.end_result["_best_before"] = int(game.end_result["_run"].get("score", 0)) + 742
		game.end_result["best"] = game.end_result["_best_before"]
	if not game.end_result.has("xp_gained"):
		game.end_result["xp_gained"] = 340
		game.end_result["level_before"] = 4
		game.end_result["xp_before"] = 380
		game.end_result["xp_next_before"] = 500
		game.end_result["level"] = 5
		game.end_result["xp"] = 220
		game.end_result["xp_next"] = 600
		game.end_result["level_ups"] = [{"level": 5, "reward_text": "+50 coins"}]
		game.end_result["next_goal"] = {"score": 10000, "text": "Score 10,000", "reward": 100}
	game.results.show_results(game.end_result["_run"], game.end_result, game.daily)
	for i in 100:
		await process_frame
	await shot(prefix + "_7a_results_tally")
	for i in 130:
		await process_frame
	await shot(prefix + "_7b_results_xp")
	for i in 200:
		await process_frame
	await shot(prefix + "_7_results")
	quit(0)


func _play(seconds: float) -> void:
	var frames := int(seconds * 60.0)
	for i in frames:
		await process_frame
		t += 1.0 / 60.0
		if game.state != "running":
			continue
		var p: Node2D = game.player
		var a: Blob = p.a
		var desired := Vector2(360.0 + 200.0 * sin(t * 0.8), 860.0 + 100.0 * sin(t * 1.7))
		var best := 1e9
		var offs: Vector2 = game.world.position
		for dp in game.droplets.get_positions():
			var s: Vector2 = dp + offs
			if s.y < a.center.y + 40.0 and s.y > a.center.y - 500.0:
				var d := s.distance_squared_to(a.center)
				if d < best:
					best = d
					desired = desired.lerp(s, 0.75)
		var tgt: Vector2 = p.targets[0]
		finger += (desired - tgt).limit_length(24.0)
		game.input.inject_drag(0, finger)
