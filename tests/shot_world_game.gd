extends SceneTree
## In-game style screenshot of the generator: fast-forwards a run at a level, then renders.
## Usage: ... -s res://tests/shot_world_game.gd -- <style> <level> <seed> <seconds>
const Pal := preload("res://tests/shot_world_palettes.gd")
const OUT := "/tmp/claude-0/s/876931534889/scratchpad/"


func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var sid := args[0] if args.size() > 0 else "candy"
	var lvl := float(args[1]) if args.size() > 1 else 5.0
	var sd := int(args[2]) if args.size() > 2 else 3
	var secs := float(args[3]) if args.size() > 3 else 20.0
	var st := Pal.get_style(sid)
	var root := get_root()
	root.add_child(Pal.make_bg(st, Vector2(720, 1280)))
	var gen := LevelGenerator.new()
	root.add_child(gen)
	gen.setup(sd, sid, "none")
	gen.style = st
	gen.droplets.setup(sid, sd)
	var view := Rect2(0, 0, 720, 1280)
	var speed := minf(Tuning.SCROLL_MAX, Tuning.SCROLL_BASE + Tuning.SCROLL_PER_LEVEL * lvl)
	var scroll := 0.0
	var t := 0.0
	var dt := 1.0 / 60.0
	while t < secs:
		t += dt
		scroll += speed * dt
		gen.position.y = scroll
		gen.update_world(dt, scroll, speed, lvl, view, false)
		gen.droplets.update_field(dt, [], view)
	for f in 20:
		t += dt
		scroll += speed * dt
		gen.position.y = scroll
		gen.update_world(dt, scroll, speed, lvl, view, false)
		gen.droplets.update_field(dt, [], view)
		await process_frame
	await RenderingServer.frame_post_draw
	var path := OUT + "game_%s_%d_%d.png" % [sid, int(lvl), sd]
	root.get_texture().get_image().save_png(path)
	print("SAVED ", path)
	quit(0)
