extends SceneTree
## Screenshot of all 10 trail styles: blobs weave side to side while the world drifts down (as in game).
## SHOT_MODE=dark renders on a dark background.

const BlobScript := preload("res://scripts/blob/blob.gd")
const TrailScript := preload("res://scripts/blob/blob_trail.gd")
const STYLES := ["goo", "sparkle", "bubbles", "rainbow", "flame", "stars", "hearts", "neon", "snow", "pixel"]
const SKIN := [["ff7eb6", "ffd1e6"], ["b65cff", "ffd6ff"], ["6fd6ff", "b48bff"], ["ffffff", "ffffff"], ["ffad42", "fff0c4"],
	["4d6bff", "ffe066"], ["ffb3d1", "ff3d7a"], ["40cf9c", "e6fff4"], ["d8f1ff", "8fc8ff"], ["ff5f6d", "ffe1e1"]]


func _initialize() -> void:
	await process_frame
	var dark := OS.get_environment("SHOT_MODE") == "dark"
	var out := OS.get_environment("SHOT_OUT")
	if out == "":
		out = "/tmp/claude-0/s/876931534889/scratchpad/blob_trails.png"
	var bg := ColorRect.new()
	bg.color = Color("1b1433") if dark else Color("fde6f1")
	bg.size = Vector2(720, 1280)
	root.add_child(bg)
	var items: Array = []
	for i in 10:
		var cell := Vector2((i % 2) * 360, (i / 2) * 256)
		var trail: Node2D = TrailScript.new()
		root.add_child(trail)
		var b: Node2D = BlobScript.new()
		b.top_margin_frac = 0.0
		root.add_child(b)
		var c := cell + Vector2(180, 80)
		b.init_blob(c, 30.0, "x", "classic")
		var pat: String = ["solid", "glitter", "gradient", "rainbow", "stripes", "stars", "hearts", "dots", "marble", "checker"][i]
		b.set_skin_data({"base": Color(SKIN[i][0]), "secondary": Color(SKIN[i][1]), "pattern": pat, "gloss": 0.85, "translucency": 0.3, "glow": 0.0})
		trail.setup(STYLES[i], Color(SKIN[i][0]))
		trail.drift = Vector2(0, 260)
		var cw := CollisionWorld.new()
		cw.bounds = Rect2(cell, Vector2(360, 256))
		var lab := Label.new()
		lab.text = STYLES[i]
		lab.position = cell + Vector2(8, 4)
		lab.add_theme_color_override("font_color", Color("fff0fa") if dark else Color("4a2040"))
		root.add_child(lab)
		items.append([b, trail, cw, c])
	var t := 0.0
	for f in 90:
		t += 1.0 / 60.0
		for it in items:
			var b: Node2D = it[0]
			var c: Vector2 = it[3]
			b.set_target(c + Vector2(sin(t * 3.2) * 110.0, sin(t * 6.4) * 14.0))
			b.step(1.0 / 60.0, it[2])
			it[1].feed(b.center, b.radius, b.velocity, 1.0 / 60.0, 0)
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out)
	print("saved ", out)
	quit(0)
