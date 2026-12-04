extends SceneTree
## Screenshot each theme: GameBackground + sample world obstacles (if the world module loads) + FX samples.
## xvfb-run -a -s "-screen 0 720x1280x24" godot --path . --rendering-driver opengl3 --resolution 720x1280 -s res://tests/shot_fx.gd [-- ids...]
const OUT := "/tmp/claude-0/s/876931534889/scratchpad/fx/"

var _obs: Array = []


func _obstacle(world: Node2D, kind: String, y: float, params: Dictionary, st: Dictionary) -> void:
	var path := "res://scripts/world/obstacles/%s.gd" % kind
	if not ResourceLoader.exists(path):
		return
	var scr: GDScript = load(path)
	if scr == null or not scr.can_instantiate():
		return
	var o: Node2D = scr.new()
	o.position = Vector2(0, y)
	if o.has_method("prepare"):
		o.prepare(kind, 7, "shot", "")
	o.setup(params, st, 6.0)
	world.add_child(o)
	_obs.append(o)


func _initialize() -> void:
	await process_frame
	var args: Array = Array(OS.get_cmdline_user_args())
	var spd := 0.3
	if args.has("fast"):
		spd = 1.0
		args.erase("fast")
	var ids: Array = ThemeStyles.IDS if args.is_empty() else args
	DirAccess.make_dir_recursive_absolute(OUT)
	for id in ids:
		var st: Dictionary = ThemeStyles.get_style(id)
		var bg := GameBackground.new()
		get_root().add_child(bg)
		bg.set_theme(id, true)
		var world := Node2D.new()
		get_root().add_child(world)
		_obs.clear()
		_obstacle(world, "block", 260, {"x": 170, "w": 220, "h": 84}, st)
		_obstacle(world, "spinner", 470, {"cx": 520, "L": 130, "speed": 1.6, "phase": 0.5}, st)
		_obstacle(world, "spike_row", 1060, {"rect": Rect2(-80, -26, 330, 52), "sh": 22.0, "edges": [{"dir": "up"}]}, st)
		var fx := FxLayer.new()
		get_root().add_child(fx)
		var ov := ScreenOverlay.new()
		get_root().add_child(ov)
		ov.set_theme(id)
		var drops: Array = st.droplet_colors
		for f in 40:
			bg.set_scroll(f * 5.0, spd)
			for o in _obs:
				o.tick(1.0 / 60.0)
			if f == 22:
				fx.collect_effect("stars", Vector2(200, 700), drops[0], false)
				fx.collect_effect("confetti", Vector2(520, 820), drops[1], false)
				fx.collect_effect("fireworks", Vector2(360, 150), drops[2], true)
				fx.splash(Vector2(150, 1000), Vector2.UP, Color("ff6fa8"), 1.2)
				fx.float_text(Vector2(360, 600), "+50", st.rare_color, 46, 0.9)
				fx.float_text(Vector2(360, 900), "COMBO x10!", Color.WHITE, 52, 1.2)
			await process_frame
		get_root().get_texture().get_image().save_png(OUT + "fx_" + id + ".png")
		for n in [bg, world, fx, ov]:
			n.queue_free()
		await process_frame
	quit(0)
