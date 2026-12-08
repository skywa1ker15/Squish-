extends SceneTree
## World-only rendered profiler (owner: world agent). Scrolls a LevelGenerator + DropletField over a plain
## background and reports per-phase wall frame time, worst frame, draw calls and the generator's own CPU cost.
## xvfb-run -a -s "-screen 0 720x1280x24" godot --path . --rendering-driver opengl3 --resolution 720x1280 \
##   --fixed-fps 60 -s res://tests/shot_world_perf.gd -- <theme> [quality] [shot]

var gen: LevelGenerator
var cw := CollisionWorld.new()
var scroll := 0.0
var time := 0.0
var level := 0.0
var fake_blob: Blob
var shot := false


func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var theme := args[0] if args.size() > 0 else "candy"
	if args.size() > 1:
		Tuning.quality = int(args[1])
	shot = args.size() > 2 and args[2] == "shot"
	var bg := ColorRect.new()
	bg.color = ThemeStyles.get_style(theme).get("bg_top", Color(0.2, 0.2, 0.3))
	bg.size = Vector2(720, 1400)
	root.add_child(bg)
	fake_blob = Blob.new()
	fake_blob.radius = Tuning.BLOB_RADIUS
	var t_setup := Time.get_ticks_usec()
	gen = LevelGenerator.new()
	root.add_child(gen)
	gen.setup(77, theme, "none")
	print("PERFW setup %.1f ms" % ((Time.get_ticks_usec() - t_setup) / 1000.0))
	for i in 10:
		await process_frame
	await _measure("early", 8.0, 0.0, 0.25)
	level = 6.0
	await _measure("mid", 6.0, 6.0, 0.0)
	level = 12.0
	await _measure("late", 8.0, 12.0, 0.0)
	if gen.has_method("start_event"):
		var d: float = gen.start_event("gauntlet")
		await _measure("gauntlet", minf(d, 8.0), 12.0, 0.0)
		gen.end_event()
		gen.start_event("droplet_rain")
		await _measure("droplet_rain", 6.0, 8.0, 0.0)
		gen.end_event()
		gen.start_event("chaser")
		await _measure("chaser", 6.0, 8.0, 0.0)
		gen.end_event()
	if shot:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/claude-0/s/876931534889/scratchpad/perf_%s.png" % theme)
	print("PERFW DONE")
	fake_blob.free()
	quit()


var _upd_us := 0


func _step(dt: float) -> int:
	time += dt
	var speed := minf(Tuning.SCROLL_MAX, Tuning.SCROLL_BASE + Tuning.SCROLL_PER_LEVEL * level)
	scroll += speed * dt
	gen.position.y = scroll
	var view := Rect2(0, 0, 720, 1280)
	# a fake blob weaving through the lower screen (drives reactions / droplet sway)
	fake_blob.center = Vector2(360 + sin(time * 1.3) * 240.0, 960 + sin(time * 0.7) * 120.0)
	var pts := PackedVector2Array()
	for i in 20:
		var a := TAU * float(i) / 20.0
		pts.append(fake_blob.center + Vector2(cos(a), sin(a)) * fake_blob.radius)
	fake_blob.points = pts
	var u0 := Time.get_ticks_usec()
	gen.update_world(dt, scroll, speed, level, view, time < Tuning.GRACE_SECONDS)
	var ur := Time.get_ticks_usec()
	_upd_us += ur - u0
	cw.clear()
	gen.register_collisions(cw, view)
	var u1 := Time.get_ticks_usec()
	gen.droplets.update_field(dt, [fake_blob], view)
	return u1 - u0


func _measure(label: String, seconds: float, lvl: float, _unused: float) -> void:
	level = lvl
	var n := int(seconds * 60)
	var wall := 0.0
	var worst := 0.0
	var dc := 0.0
	var gus := 0.0
	var gworst := 0.0
	var dus := 0.0
	var last := Time.get_ticks_usec()
	var walls: Array[float] = []
	_upd_us = 0
	for i in n:
		var d0 := Time.get_ticks_usec()
		var g := _step(1.0 / 60.0)
		var d1 := Time.get_ticks_usec()
		gus += g
		gworst = maxf(gworst, g)
		dus += d1 - d0 - g
		await process_frame
		var now := Time.get_ticks_usec()
		var w := (now - last) / 1000.0
		last = now
		if i > 0:
			wall += w
			worst = maxf(worst, w)
			walls.append(w)
		dc += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	walls.sort()
	var med: float = walls[walls.size() / 2] if walls.size() > 0 else 0.0
	var p95: float = walls[int(walls.size() * 0.95)] if walls.size() > 0 else 0.0
	print("PERFW %-13s wall=%.2fms median=%.2fms p95=%.1fms worst=%.1fms drawcalls=%.0f gen=%.3fms(update %.3f, worst %.2fms) droplets=%.3fms obstacles=%d drops=%d" % [
		label, wall / maxf(1.0, n - 1), med, p95, worst, dc / n, gus / n / 1000.0, _upd_us / float(n) / 1000.0, gworst / 1000.0, dus / n / 1000.0,
		gen.get_obstacles().size(), gen.droplets.active_count()])
