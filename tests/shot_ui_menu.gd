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
		Save.data["stats"]["total_near_misses"] = 312
		Save.data["stats"]["total_zones"] = 14
		Save.data["stats"]["best_zone"] = 4
		Save.data["player"] = {"level": 7, "xp": 240, "total_xp": 3100, "seen_level": 6, "seen_xp": 300}
		Save.data["capsule"]["tokens"] = 2
		Save.data["daily"]["streak"] = 3
		var Progress = root.get_node("Progress")
		Progress.date_override = {}
		Save.data["daily"]["last_completed_day"] = Progress._day_number(Time.get_date_dict_from_system()) - 1
		Save.data["goals"]["claimed"] = 5000
		var act: Array = Save.data["missions"]["active"]
		if act.size() == 3:
			act[0]["progress"] = int(act[0]["target"])
			act[0]["done"] = true
			act[1]["progress"] = int(act[1]["target"]) / 2
		Progress.refresh_unlocks()
		root.get_node("Notify").clear_all()
		Save.coins = 2500
	if OS.get_environment("HAT") != "":
		Save.own("hat", OS.get_environment("HAT"))
		Save.equip("hat", OS.get_environment("HAT"))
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
	if OS.get_environment("NOTIFY") == "":
		root.get_node("Notify").clear_all()
	if OS.get_environment("CAPSULE") != "":
		# open the capsule machine overlay; CAPSULE=spin also runs the reveal (FRAMES2 frames later)
		var menu = Router.current
		menu.get_buttons()["capsule"].pressed.emit()
		for f in 40:
			await process_frame
		if OS.get_environment("CAPSULE") == "spin":
			var ov = root.get_tree().get_nodes_in_group("ui_dialog")[0]
			ov.open_button.pressed.emit()
			var f2 := int(OS.get_environment("FRAMES2")) if OS.get_environment("FRAMES2") != "" else 200
			var seq := int(OS.get_environment("SEQ")) if OS.get_environment("SEQ") != "" else 0
			for f in f2:
				await process_frame
				if seq > 0 and f % seq == 0:
					root.get_texture().get_image().save_png(out.get_basename() + "_%03d.png" % f)
	if OS.get_environment("CHEST") != "":
		# chest opening overlay: CHEST=common|rare|epic, captured FRAMES2 frames after it opens
		var P = root.get_node("Progress")
		var ct := OS.get_environment("CHEST")
		P.grant_reward({"chest": ct, "notify": false})
		load("res://scripts/ui/chest_overlay.gd").open(Router.current, P.open_chest(ct))
		var f3 := int(OS.get_environment("FRAMES2")) if OS.get_environment("FRAMES2") != "" else 200
		for f in f3:
			await process_frame
	if OS.get_environment("DIALOG") != "":
		var menu2 = Router.current
		menu2.get_buttons()[OS.get_environment("DIALOG")].pressed.emit()
		for f in 40:
			await process_frame
	if OS.get_environment("TOASTS") != "":
		# preview the compact in-game toasts (pretend the game screen is current)
		Router.current_name = "game"
		var N = root.get_node("Notify")
		N.mission_complete("Pull off 8 near misses in one run", 35)
		N.achievement("Daredevil", "Pull off 100 near misses  ·  +100 Goo")
		for f in 30:
			await process_frame
	if OS.get_environment("BACK") != "":
		Router.handle_back()
		for f in 30:
			await process_frame
	root.get_texture().get_image().save_png(out)
	print("saved ", out)
	quit(0)
