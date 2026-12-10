extends SceneTree
## Adventure screenshots (owner: adventure agent). One scenario per process:
##   xvfb-run -a -s "-screen 0 720x1280x24" godot --path . --rendering-driver opengl3 --resolution 720x1280 \
##     --fixed-fps 60 -s res://tests/shot_adventure.gd -- <scenario> [level_id] [extra]
## scenarios: map [focus] | level <id> [seconds] | finish <id> | boss <id> [attack] | results <id> | fail <id>
## Output: /tmp/claude-0/s/876931534889/scratchpad/adv/<scenario>_<id>[_extra].png

const OUT := "/tmp/claude-0/s/876931534889/scratchpad/adv/"
const DT := 1.0 / 60.0

var AD: GDScript
var game: Node2D
var auto_boss := false   ## results scenario: collect power cores automatically so the boss falls


func shot(name: String) -> void:
	var nt: Node = root.get_node_or_null("Notify")
	if nt != null and nt.has_method("clear_all"):
		nt.clear_all()   # meta toasts / unlock cards (C) would cover the scene
	await process_frame
	await process_frame
	var img := root.get_texture().get_image()
	img.save_png(OUT + name + ".png")
	print("saved ", OUT + name + ".png")


func _initialize() -> void:
	await process_frame
	DirAccess.make_dir_recursive_absolute(OUT)
	root.theme = UiKit.theme()
	var SaveN: Node = root.get_node("Save")
	SaveN.persist = false
	AD = load("res://scripts/adventure/adventure_data.gd")
	var args := OS.get_cmdline_user_args()
	var sc: String = args[0] if args.size() > 0 else "map"
	var id: String = args[1] if args.size() > 1 else "w1_3"
	var extra: String = args[2] if args.size() > 2 else ""
	_fake_progress()
	match sc:
		"map":
			var Router: Node = root.get_node("Router")
			Router.instant = true
			Router.set_host(root)
			Router.goto("world_map", {"focus": id})
			for i in 50:
				await process_frame
			await shot("map_" + id)
			if extra == "scroll":
				var scr: Node = _find_map(root)
				if scr != null:
					scr.scroll.scroll_vertical = maxi(0, int(scr.scroll.scroll_vertical) - 1300)
					for i in 10:
						await process_frame
					await shot("map_" + id + "_up")
			if extra == "tap":
				var scr2: Node = _find_map(root)
				var nxt: String = AD.next_level_id(id)
				if scr2 != null and nxt != "":
					scr2.on_node_tapped(nxt)
					for i in 9:
						await process_frame
					await shot("map_" + id + "_hop")
		"level", "finish", "boss", "results", "fail":
			game = load("res://scripts/game/game.gd").new()
			game.setup({"mode": "adventure", "level_id": id})
			root.add_child(game)
			for i in 30:
				await process_frame
			if sc == "level" and extra == "ready":
				await shot("level_%s_ready" % id)
				return quit()
			game.input.inject_touch(0, true, Vector2(360, 1000))
			await process_frame
			await process_frame
			game.input.inject_touch(0, false, Vector2(360, 1000))
			match sc:
				"level":
					_ff(float(extra) if extra != "" else 14.0, func() -> bool: return false)
					await _live(1.2)
					await shot("level_" + id)
				"finish":
					_ff(400.0, func() -> bool: return game.world.finish_node != null and game.world.finish_local + game.scroll > 380.0)
					await _live(0.8)
					await shot("finish_" + id)
				"boss":
					_ff(200.0, func() -> bool: return game.world.get_boss() != null)
					var b: Node2D = game.world.get_boss()
					if extra == "" or extra == "enter":
						await _live(1.6)
						await shot("boss_%s_enter" % id)
					else:
						b.skip_intro()
						_ff(3.0, func() -> bool: return false)
						if extra == "open":
							_ff(60.0, func() -> bool: return b.state == "open")
							await _live(1.0)
						elif extra == "phase3":
							b.hp = 4
							b.phase = 3
							b.force_attack("lanes")
							await _live(0.95)
						else:
							b.force_attack(extra)
							await _live(0.7 if extra != "radial" else 1.4)
						await shot("boss_%s_%s" % [id, extra])
				"results":
					auto_boss = true
					_ff(400.0, func() -> bool: return game.state == "dying")
					await _live(6.5)
					await shot("results_" + id)
				"fail":
					_ff(25.0, func() -> bool: return false)
					game.run.invuln = 0.0
					game.run.hp = 1
					game._hit(game.player.a, "Spinner", game.player.a.center, Vector2.UP, false)
					if game.state != "dying":
						game.run.invuln = 0.0
						game.run.hp = 1
						game._hit(game.player.a, "Spinner", game.player.a.center, Vector2.UP, false)
					await _live(6.0)
					await shot("fail_" + id)
	quit()


## Some progress so the map / results look lived-in: world 1 mostly done, world 2 open.
func _fake_progress() -> void:
	AD.reset_progress()
	var masks := [7, 7, 3, 7, 1, 3, 7, 3, 0, 0]
	for i in 8:
		AD.record_result(AD.level_id(1, i + 1), masks[i], 1000 + 437 * i)
	var p: Dictionary = AD.progress()
	(p.seen_unlocks as Dictionary)["2"] = true
	for i in 3:
		AD.record_result(AD.level_id(2, i + 1), [7, 3, 1][i], 2000)


## Fast-forward game time without rendering (blob kept invulnerable), until cond() or `secs`.
func _ff(secs: float, cond: Callable) -> void:
	var t := 0.0
	while t < secs:
		if game.state == "running":
			game.run.invuln = 100.0
		game._process(DT)
		t += DT
		if auto_boss:
			var b: Node2D = game.world.get_boss()
			if b != null and not (b.cores as Array).is_empty():
				b.debug_collect_all()
		if cond.call():
			return


## Real frames (rendered), blob invulnerable.
func _live(secs: float) -> void:
	var n := int(secs * 60.0)
	for i in n:
		if game.state == "running":
			game.run.invuln = 100.0
		await process_frame


func _find_map(n: Node) -> Node:
	if n.get_script() != null and str(n.get_script().resource_path).ends_with("world_map_screen.gd"):
		return n
	for c in n.get_children():
		var r := _find_map(c)
		if r != null:
			return r
	return null
