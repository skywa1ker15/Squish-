extends SceneTree
## Screenshot of a screen via the Router. SCREEN env var (default menu), SHOT_OUT output path.

func _initialize() -> void:
	await process_frame
	root.theme = UiKit.theme()
	var scr := OS.get_environment("SCREEN")
	if scr == "":
		scr = "menu"
	var out := OS.get_environment("SHOT_OUT")
	if out == "":
		out = "/tmp/claude-0/s/876931534889/scratchpad/%s.png" % scr
	var Save = root.get_node("Save")
	var Router = root.get_node("Router")
	Save.persist = false
	if OS.get_environment("RICH") != "":
		Save.coins = 2500
		Save.set_best_score(7340)
		Save.own("skin", "lime")
		Save.own("skin", "taffy")
		Save.own("eyes", "sparkle")
		Save.own("trail", "rainbow")
		Save.own("theme", "ocean")
		Save.equip("skin", "taffy")
		Save.equip("eyes", "sparkle")
		Save.data["stats"]["games_played"] = 42
		Save.data["stats"]["total_score"] = 98123
		Save.data["stats"]["best_combo"] = 37
		Save.data["stats"]["total_droplets"] = 2210
		Save.data["stats"]["total_time"] = 3921.0
		Save.data["stats"]["longest_run"] = 141.0
		Save.data["stats"]["deaths_by_cause"] = {"spinner": 9, "blade": 7, "laser": 5, "crushed": 3, "magnet": 2}
	var host := Node.new()
	root.add_child(host)
	Router.set_host(host)
	Router.instant = true
	var params := {}
	if OS.get_environment("TAB") != "":
		params["tab"] = OS.get_environment("TAB")
	Router.goto(scr, params)
	var frames := int(OS.get_environment("FRAMES")) if OS.get_environment("FRAMES") != "" else 45
	for f in frames:
		await process_frame
	if OS.get_environment("BACK") != "":
		Router.handle_back()
		for f in 30:
			await process_frame
	root.get_texture().get_image().save_png(out)
	print("saved ", out)
	quit(0)
