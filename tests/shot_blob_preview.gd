extends SceneTree
## Screenshot + cost check: 20 BlobPreviews on one screen (16 idle cards + 4 orbit trail previews),
## configured both before and after entering the tree, inside a ScrollContainer like the Collection screen.

const PreviewScript := preload("res://scripts/blob/blob_preview.gd")
const EYES := ["classic", "sleepy", "sparkle", "cyclops", "angry", "star", "heart", "shades", "dot", "googly"]
const TRAILS := ["goo", "rainbow", "stars", "neon"]


func _initialize() -> void:
	await process_frame
	var out := OS.get_environment("SHOT_OUT")
	if out == "":
		out = "/tmp/claude-0/s/876931534889/scratchpad/blob_previews.png"
	var bg := ColorRect.new()
	bg.color = Color("fde6f1")
	bg.size = Vector2(720, 1280)
	root.add_child(bg)
	var scroll := ScrollContainer.new()
	scroll.size = Vector2(720, 1280)
	root.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	scroll.add_child(grid)
	var previews: Array = []
	for i in 20:
		var card := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(1, 1, 1, 0.75)
		sb.set_corner_radius_all(28)
		card.add_theme_stylebox_override("panel", sb)
		card.custom_minimum_size = Vector2(168, 200)
		grid.add_child(card)
		var pv: Control = PreviewScript.new()
		pv.custom_minimum_size = Vector2(168, 200)
		if i % 2 == 0:
			pv.configure("skin%d" % i, EYES[i % EYES.size()], TRAILS[i - 16] if i >= 16 else "", "orbit" if i >= 16 else "idle")
			card.add_child(pv)
		else:
			card.add_child(pv)
			pv.configure("skin%d" % i, EYES[i % EYES.size()], TRAILS[i - 16] if i >= 16 else "", "orbit" if i >= 16 else "idle")
		previews.append(pv)
	for f in 30:
		await process_frame
	# frame cost of the whole screen (process + draw) over 120 frames
	var t0 := Time.get_ticks_usec()
	var proc := 0.0
	for f in 120:
		await process_frame
		proc += Performance.get_monitor(Performance.TIME_PROCESS)
	var ms := float(Time.get_ticks_usec() - t0) / 120.0 / 1000.0
	print("INFO 20 previews: %.2f ms per frame wall (software GL), _process time %.2f ms per frame" % [ms, proc / 120.0 * 1000.0])
	var p0: Control = previews[1]
	p0.jiggle(1.0)
	for f in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out)
	print("saved ", out)
	quit(0)
