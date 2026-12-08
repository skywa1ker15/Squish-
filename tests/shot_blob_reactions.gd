extends SceneTree
## Screenshot sheet of the blob's personality: every react() kind, set_charge, dash, fever, danger and idle life.
## Each cell runs its own blob/world for `frames` frames after triggering, then the whole sheet is captured.
##   xvfb-run -a -s "-screen 0 720x1280x24" godot --path . --rendering-driver opengl3 --resolution 720x1280 \
##     --fixed-fps 60 -s res://tests/shot_blob_reactions.gd     (SHOT_OUT overrides the png path)

const BlobScript := preload("res://scripts/blob/blob.gd")

const CASES := [
	# [label, eyes, skin base, pattern, frames run before the shot, trigger frame]
	["react: near_miss", "classic", "ff7eb6", "solid", 70, 58],
	["react: nervous", "classic", "6fd6ff", "gradient", 70, 40],
	["react: relief", "classic", "40cf9c", "dots", 70, 56],
	["react: celebrate", "sparkle", "ffad42", "stripes", 70, 52],
	["react: bored", "classic", "b65cff", "glitter", 70, 25],
	["react: charge", "angry", "ff6b9d", "swirl", 70, 60],
	["set_charge(1.0)", "classic", "ff5f6d", "solid", 70, 20],
	["dash(right)", "classic", "4fc3ff", "solid", 70, 66],
	["set_fever(true)", "classic", "ff7eb6", "solid", 70, 20],
	["set_danger(1.0)", "classic", "5fe08a", "solid", 70, 10],
	["idle life (undriven 4 s)", "classic", "ffd23f", "solid", 260, 0],
	["neutral (driven, still)", "classic", "a77bff", "solid", 70, 0],
]


func _initialize() -> void:
	await process_frame
	var out := OS.get_environment("SHOT_OUT")
	if out == "":
		out = "/tmp/claude-0/s/876931534889/scratchpad/blob_reactions.png"
	var bg := ColorRect.new()
	bg.color = Color("fde6f1")
	bg.size = Vector2(720, 1280)
	root.add_child(bg)
	var runs := []
	var total := 0
	for i in CASES.size():
		var cs: Array = CASES[i]
		var cell := Vector2((i % 3) * 240, (i / 3) * 320)
		var c := cell + Vector2(120, 160)
		var cw := CollisionWorld.new()
		cw.bounds = Rect2(cell, Vector2(240, 320))
		var b: Node2D = BlobScript.new()
		b.top_margin_frac = 0.0
		root.add_child(b)
		b.init_blob(c, 50.0, "x", cs[1])
		b.set_skin_data({"base": Color(cs[2]), "secondary": Color(cs[2]).lerp(Color.WHITE, 0.6), "pattern": cs[3],
			"gloss": 0.85, "translucency": 0.3})
		b.get_node("Face").auto_blink = false
		if i == 7:
			b.teleport(c + Vector2(-60, 0))
			b.set_target(c + Vector2(-60, 0))
		elif i != 10:
			b.set_target(c)
		var lab := Label.new()
		lab.text = cs[0]
		lab.position = cell + Vector2(0, 268)
		lab.size = Vector2(240, 24)
		lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lab.add_theme_font_size_override("font_size", 15)
		lab.add_theme_color_override("font_color", Color("4a2040"))
		root.add_child(lab)
		runs.append([b, cw, cs[4], cs[5], i])
		total = maxi(total, cs[4])
	for f in total:
		for r in runs:
			var b = r[0]
			var start: int = total - r[2]
			var lf: int = f - start
			if lf < 0:
				continue
			if lf == r[3]:
				match r[4]:
					0: b.react("near_miss")
					1: b.react("nervous")
					2: b.react("relief")
					3: b.react("celebrate")
					4: b.react("bored")
					5: b.react("charge")
					6: b.set_charge(1.0)
					7:
						b.release()
						b.dash(Vector2.RIGHT)
					8: b.set_fever(true)
					9: b.set_danger(1.0)
			b.step(1.0 / 60.0, r[1])
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out)
	print("saved ", out)
	quit(0)
