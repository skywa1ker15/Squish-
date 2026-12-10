extends SceneTree
## Environment sheet: every theme x variant (dawn / day / dusk / night) through the real GameBackground
## (low-res render + composite), with sample world obstacles + droplet dots on top to judge readability.
## xvfb-run -a -s "-screen 0 720x1280x24" godot --path . --rendering-driver opengl3 --resolution 720x1280 \
##   -s res://tests/shot_env.gd [-- out=<dir> q=<0|1|2> weather=<id> themes...]
## Writes env_<theme>_<variant>.png (or env_<theme>_w_<weather>.png with weather=).

var OUT := "/tmp/claude-0/s/876931534889/scratchpad/vfx/env/"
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
	var ids: Array = []
	var weather := ""
	var variants := [0, 1, 2, 3]
	for a in args:
		var s := String(a)
		if s.begins_with("out="):
			OUT = s.substr(4)
		elif s.begins_with("q="):
			Tuning.quality = int(s.substr(2))
		elif s.begins_with("weather="):
			weather = s.substr(8)
			variants = [-1]
		elif s.begins_with("v="):
			variants = [int(s.substr(2))]
		else:
			ids.append(s)
	if ids.is_empty():
		ids = ThemeStyles.IDS
	DirAccess.make_dir_recursive_absolute(OUT)
	var bg := GameBackground.new()
	get_root().add_child(bg)
	for id in ids:
		var st: Dictionary = ThemeStyles.get_style(id)
		var world := Node2D.new()
		get_root().add_child(world)
		_obs.clear()
		_obstacle(world, "block", 300, {"x": 170, "w": 220, "h": 84}, st)
		_obstacle(world, "spinner", 560, {"cx": 520, "L": 130, "speed": 1.6, "phase": 0.5}, st)
		_obstacle(world, "spike_row", 1090, {"rect": Rect2(-80, -26, 330, 52), "sh": 22.0, "edges": [{"dir": "up"}]}, st)
		var dots := Node2D.new()
		var drops: Array = st.droplet_colors
		dots.draw.connect(func() -> void:
			for i in 7:
				var c: Color = drops[i % drops.size()]
				var p := Vector2(110 + i * 85, 820 + 40 * sin(float(i)))
				dots.draw_circle(p, 15.0, c.darkened(0.35))
				dots.draw_circle(p, 12.0, c)
				dots.draw_circle(p + Vector2(-4, -4), 4.0, Color(1, 1, 1, 0.8)))
		get_root().add_child(dots)
		for v in variants:
			bg.set_theme(id, true)
			bg.set_variant(v, true)
			bg.set_weather(weather)
			for f in 70:
				bg.set_scroll(f * 4.0, 0.3)
				for o in _obs:
					o.tick(1.0 / 60.0)
				await process_frame
			var name := "env_%s_%s.png" % [id, ("w_" + weather) if weather != "" else ThemeStyles.VARIANT_NAMES[v]]
			get_root().get_texture().get_image().save_png(OUT + name)
		world.queue_free()
		dots.queue_free()
		await process_frame
	print("ENV SHOTS DONE")
	quit(0)
