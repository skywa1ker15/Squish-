extends SceneTree
## Screenshot: every skin pattern (rows 1-4) and every eye style (rows 4-6) of the blob.
## xvfb-run -a -s "-screen 0 720x1280x24" godot --path . --rendering-driver opengl3 --resolution 720x1280 -s res://tests/shot_blob.gd

const BlobScript := preload("res://scripts/blob/blob.gd")

const SKINS := [
	["solid", "ff7eb6", "ffd1e6", 0.85, 0.3, 0.0],
	["gradient", "6fd6ff", "b48bff", 0.85, 0.3, 0.0],
	["stripes", "ffad42", "fff0c4", 0.8, 0.2, 0.0],
	["dots", "40cf9c", "e6fff4", 0.8, 0.25, 0.0],
	["stars", "4d6bff", "ffe066", 0.85, 0.2, 0.3],
	["swirl", "ff6b9d", "ffd56b", 0.8, 0.25, 0.0],
	["galaxy", "24164f", "7f5cff", 0.9, 0.2, 0.6],
	["rainbow", "ffffff", "ffffff", 0.9, 0.3, 0.2],
	["marble", "ece6fb", "8a6bd1", 0.9, 0.35, 0.0],
	["checker", "ff5f6d", "ffe1e1", 0.8, 0.2, 0.0],
	["hearts", "ffb3d1", "ff3d7a", 0.85, 0.3, 0.0],
	["lava", "6e1a10", "ffa62b", 0.7, 0.1, 0.7],
	["glitter", "b65cff", "ffd6ff", 0.9, 0.3, 0.4],
]
const EYES := ["classic", "sleepy", "sparkle", "cyclops", "angry", "star", "heart", "shades", "dot", "googly"]

var blobs: Array = []
var cw := CollisionWorld.new()


func _initialize() -> void:
	await process_frame
	var out := OS.get_environment("SHOT_OUT")
	if out == "":
		out = "/tmp/claude-0/s/876931534889/scratchpad/blob_skins.png"
	var bg := ColorRect.new()
	bg.color = Color("fde6f1")
	bg.size = Vector2(720, 1280)
	root.add_child(bg)
	var stage := Node2D.new()
	root.add_child(stage)
	cw.bounds = Rect2(0, 0, 720, 1280)
	var mode := OS.get_environment("SHOT_MODE")
	if mode == "matrix":
		_matrix(stage)
	elif mode == "eyes" or mode == "expr":
		_zoom(stage, mode)
	else:
		_grid(stage)
	for f in 40:
		for b in blobs:
			b.step(1.0 / 60.0, cw)
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out)
	print("saved ", out)
	quit(0)


func _zoom(stage: Node2D, mode: String) -> void:
	var exprs := ["idle", "happy", "excited", "squint", "surprised", "hurt", "dizzy", "sleepy", "determined", "idle"]
	for i in 10:
		var b: Node2D = BlobScript.new()
		b.top_margin_frac = 0.0
		stage.add_child(b)
		var p := Vector2(185 + (i % 2) * 350, 130 + (i / 2) * 250)
		var s: Array = SKINS[(i * 3) % SKINS.size()] if mode == "eyes" else SKINS[0]
		var eye: String = EYES[i] if mode == "eyes" else ("classic" if i < 9 else "sparkle")
		b.init_blob(p, 92.0, "x", eye)
		b.set_skin_data({"base": Color(s[1]), "secondary": Color(s[2]), "pattern": s[0], "gloss": s[3], "translucency": s[4], "glow": s[5]})
		b.get_node("Face").auto_blink = false
		if mode == "expr":
			b.set_expression(exprs[i], 0.0)
		var lab := Label.new()
		lab.text = eye if mode == "eyes" else exprs[i]
		lab.position = p + Vector2(-60, 108)
		lab.size = Vector2(120, 20)
		lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lab.add_theme_color_override("font_color", Color("4a2040"))
		root.add_child(lab)
		blobs.append(b)


## every eye style (columns) x every expression (rows), plus squeezed / blinking variants in the last row
func _matrix(stage: Node2D) -> void:
	var exprs := ["idle", "happy", "excited", "squint", "surprised", "hurt", "dizzy", "sleepy", "determined", "idle"]
	for row in 10:
		for col in 10:
			var b: Node2D = BlobScript.new()
			b.top_margin_frac = 0.0
			stage.add_child(b)
			var p := Vector2(38 + col * 71, 70 + row * 124)
			b.init_blob(p, 27.0, "x", EYES[col])
			var sk: Array = SKINS[(row + col) % SKINS.size()]
			b.set_skin_data({"base": Color(sk[1]), "secondary": Color(sk[2]), "pattern": sk[0], "gloss": sk[3], "translucency": sk[4], "glow": 0.0})
			if row == 9:
				b.squeeze_input = col % 2 == 0
				b.get_node("Face").blink_now()
				b.get_node("Face")._blink_t = 0.04
			else:
				b.get_node("Face").auto_blink = false
			b.set_expression(exprs[row], 0.0)
			blobs.append(b)


func _grid(stage: Node2D) -> void:
	var cols := 4
	var cell := Vector2(180, 210)
	var idx := 0
	var total := SKINS.size() + EYES.size()
	for i in total:
		var b: Node2D = BlobScript.new()
		b.top_margin_frac = 0.0
		stage.add_child(b)
		var p := Vector2(90 + (idx % cols) * cell.x, 100 + (idx / cols) * cell.y)
		if i < SKINS.size():
			var s: Array = SKINS[i]
			b.init_blob(p, 52.0, "x", EYES[i % EYES.size()] if i >= 99 else "classic")
			b.set_skin_data({"base": Color(s[1]), "secondary": Color(s[2]), "pattern": s[0], "gloss": s[3], "translucency": s[4], "glow": s[5]})
		else:
			var e: String = EYES[i - SKINS.size()]
			b.init_blob(p, 52.0, "x", e)
			var s2: Array = SKINS[(i * 5) % SKINS.size()]
			b.set_skin_data({"base": Color(s2[1]), "secondary": Color(s2[2]), "pattern": s2[0], "gloss": s2[3], "translucency": s2[4], "glow": s2[5]})
		var lab := Label.new()
		lab.text = SKINS[i][0] if i < SKINS.size() else EYES[i - SKINS.size()]
		lab.position = p + Vector2(-60, 66)
		lab.size = Vector2(120, 20)
		lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lab.add_theme_color_override("font_color", Color("4a2040"))
		root.add_child(lab)
		b.get_node("Face").auto_blink = false
		blobs.append(b)
		idx += 1
