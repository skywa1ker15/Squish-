extends SceneTree
## v1.2 power-up screenshots: every pickup bubble, each power-up active (chips, effects), shield break, goal card.
## xvfb-run -a -s "-screen 0 720x1280x24" godot --path . --rendering-driver opengl3 --resolution 720x1280 \
##   --fixed-fps 60 -s res://tests/shot_powerups.gd [-- <theme> <out_dir>]

var OUT := "/tmp/claude-0/s/876931534889/scratchpad/pw/"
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
	if args.size() > 1:
		OUT = args[1].trim_suffix("/") + "/"
	DirAccess.make_dir_recursive_absolute(OUT)
	game = load("res://scripts/game/game.gd").new()
	game.setup({"mode": "endless", "seed": 77, "theme": theme})
	root.add_child(game)
	for i in 30:
		await process_frame
	game.input.inject_touch(0, true, finger)
	await _play(9.0)
	# every pickup bubble on screen at once (world-local positions inside the view)
	var f: Node2D = game.pw_field
	var ids: Array = load("res://scripts/game/powerups.gd").IDS
	for i in ids.size():
		var sp := Vector2(150.0 + 210.0 * float(i % 3), 330.0 + 190.0 * float(i / 3))
		f.spawn_at(ids[i], sp - f.position)
	game.powerups.goals_enabled = false
	await _play(0.6, false)
	await shot("pw_0_bubbles")
	f.clear()
	game.powerups.goals_enabled = true
	for id in ids:
		game.grant_powerup(id)
		await _play(0.25)
		await shot("pw_1_%s_pickup" % id)
		await _play(1.6)
		await shot("pw_2_%s_active" % id)
		game.powerups.end(id)
		await _play(0.4)
	# everything stacked + warning blink
	for id in ["magnet", "shield", "double", "ghost"]:
		game.grant_powerup(id)
	await _play(1.5)
	await shot("pw_3_stacked")
	game.powerups._left["magnet"] = 1.2
	game.powerups._left["ghost"] = 1.2
	await _play(0.2)
	await shot("pw_4_ending")
	game.powerups.end_all()
	await _play(0.5)
	# shield break
	game.grant_powerup("shield")
	await _play(0.6)
	game.run.invuln = 0.0
	game._hit(game.player.a, "Test", game.player.a.center + Vector2(0, -40), Vector2.DOWN, false)
	await _play(0.12)
	await shot("pw_5_shield_break")
	await _play(1.0)
	# giant smashing through
	game.grant_powerup("giant")
	await _play(3.0)
	await shot("pw_6_giant_run")
	game.powerups.end_all()
	# micro goal card
	game.powerups._goal_next = 0.0
	await _play(0.6)
	await shot("pw_7_goal")
	if not game.powerups.goal.is_empty():
		game.powerups.goal.progress = int(game.powerups.goal.target)
		game.run.set(str(game.powerups.goal.stat), int(game.run.get(str(game.powerups.goal.stat))) + 40)
	await _play(0.25)
	await shot("pw_8_goal_done")
	print("SHOTS DONE")
	quit()


func _play(seconds: float, steer: bool = true) -> void:
	var n := int(seconds * 60.0)
	for i in n:
		await process_frame
		t += 1.0 / 60.0
		if game.state != "running":
			continue
		game.run.hp = 3
		if steer:
			var to := Vector2(360.0 + 160.0 * sin(t * 0.7), 900.0)
			finger += (to - game.player.targets[0]).limit_length(14.0)
			game.input.inject_drag(0, finger)
