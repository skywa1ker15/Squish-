extends SceneTree
## "Alive world" screenshots: background + near parallax layer + creature event + the new FX
## (near_miss, dash_burst, smash) per theme; optional modes: fever, wipe (mid zone transition), q0.
## timeout 300 xvfb-run -a -s "-screen 0 720x1280x24" godot --path . --rendering-driver opengl3 --resolution 720x1280 --fixed-fps 60 -s res://tests/shot_fx_alive.gd -- [fever|wipe|q0] [ids...]
const OUT := "/tmp/claude-0/s/876931534889/scratchpad/fx/"


func _initialize() -> void:
	await process_frame
	var args: Array = Array(OS.get_cmdline_user_args())
	var mode := ""
	for m in ["fever", "wipe", "q0"]:
		if args.has(m):
			mode = m
			args.erase(m)
	if mode == "q0":
		Tuning.quality = 0
	var ids: Array = ThemeStyles.IDS if args.is_empty() else args
	DirAccess.make_dir_recursive_absolute(OUT)
	for id in ids:
		var st: Dictionary = ThemeStyles.get_style(id)
		var bg := GameBackground.new()
		get_root().add_child(bg)
		bg.set_theme(id, true)
		var fx := FxLayer.new()
		get_root().add_child(fx)
		var ov := ScreenOverlay.new()
		get_root().add_child(ov)
		ov.set_theme(id)
		var hs: Array = []
		for c in bg.get_children():
			if c is Control and c.has_meta("fg") and not c.is_queued_for_deletion():
				hs.append(c)
		var fg: Node2D = (hs[0] as Control).get_meta("fg")
		var drops: Array = st.droplet_colors
		var nxt: String = ThemeStyles.IDS[(ThemeStyles.IDS.find(id) + 1) % ThemeStyles.IDS.size()]
		var shot_at := 150
		for f in shot_at + 1:
			bg.set_scroll(f * 7.0, 0.5)
			if f == 4:
				fg.trigger_event()
			if mode == "fever":
				if f == 60:
					bg.set_fever(true)
					ov.set_fever(1.0)
				if f > 60:
					fx.fever_aura(Vector2(360, 900), 58.0)
				if f == 120:
					bg.pulse(1.0)
			if mode == "wipe" and f == 118:
				bg.set_theme(nxt)
				ov.zone_wipe(ThemeStyles.get_style(nxt).bg_accent)
				fx.zone_transition(ThemeStyles.get_style(nxt).bg_accent)
			if mode == "" or mode == "q0":
				if f == 138:
					fx.smash(Vector2(250, 420), st.solid)
				if f == 141:
					fx.dash_burst(Vector2(470, 760), Vector2(0.2, -1.0), drops[0])
				if f == 143:
					fx.near_miss(Vector2(220, 1010))
					fx.float_text(Vector2(220, 940), "CLOSE!", Color("bff8ff"), 46, 0.9)
			await process_frame
		var tag: String = String(id) if mode == "" else "%s_%s" % [mode, id]
		get_root().get_texture().get_image().save_png(OUT + "alive_" + tag + ".png")
		for n in [bg, fx, ov]:
			n.queue_free()
		await process_frame
	quit(0)
