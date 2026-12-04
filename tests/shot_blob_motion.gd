extends SceneTree
## Screenshot of the blob in dynamic states: stretch while driven, braking squash, squeeze in a slot,
## impact on a block, safe-zone shield, spawn pop, death inflate, invulnerability, glow skin.

const BlobScript := preload("res://scripts/blob/blob.gd")

var cases: Array = []   # [blob, cw, frames, setup Callable per frame]


class Deco:
	extends Node2D
	var rects: Array = []

	func _draw() -> void:
		for r in rects:
			draw_rect(r, Color("b9a6e8"))
			draw_rect(r, Color("7d66c4"), false, 3.0)


func _initialize() -> void:
	await process_frame
	var out := OS.get_environment("SHOT_OUT")
	if out == "":
		out = "/tmp/claude-0/s/876931534889/scratchpad/blob_motion.png"
	var bg := ColorRect.new()
	bg.color = Color("fde6f1")
	bg.size = Vector2(720, 1280)
	root.add_child(bg)
	var deco := Deco.new()
	root.add_child(deco)
	var labels := ["stretch (driven right)", "braking squash", "squeeze through slot", "impact on block",
		"safe-zone shield", "spawn pop", "death inflate", "glow skin, fast up"]
	var frames := [9, 22, 50, 14, 30, 8, 20, 9]
	var shot_frame := 52
	for i in 8:
		var cell := Vector2((i % 2) * 360, (i / 2) * 320)
		var c := cell + Vector2(180, 170)
		var cw := CollisionWorld.new()
		cw.bounds = Rect2(cell, Vector2(360, 320))
		var b: Node2D = BlobScript.new()
		b.top_margin_frac = 0.0
		root.add_child(b)
		b.init_blob(c, 46.0, "x", ["classic", "sparkle", "classic", "googly", "classic", "classic", "classic", "dot"][i])
		b.set_skin_data({"base": Color(["ff7eb6", "6fd6ff", "40cf9c", "ffad42", "b65cff", "ff6b9d", "ff5f6d", "24164f"][i]),
			"secondary": Color(["ffd1e6", "b48bff", "e6fff4", "fff0c4", "ffd6ff", "ffd56b", "ffe1e1", "7f5cff"][i]),
			"pattern": ["solid", "gradient", "dots", "stripes", "glitter", "swirl", "checker", "galaxy"][i],
			"gloss": 0.85, "translucency": 0.3, "glow": 0.8 if i == 7 else 0.0})
		b.get_node("Face").auto_blink = false
		match i:
			0:
				b.teleport(c + Vector2(-110, 0))
				b.set_target(c + Vector2(160, 0))
			1:
				b.teleport(c + Vector2(-140, 0))
				b.set_target(c + Vector2(40, 0))
			2:
				var gap := Tuning.SQUEEZE_GAP
				var y := c.y - 40.0
				var lw := 180.0 - gap * 0.5
				cw.add_solid(Geo.rect(Vector2(cell.x + lw * 0.5, y), Vector2(lw, 36)))
				cw.add_solid(Geo.rect(Vector2(cell.x + 360 - lw * 0.5, y), Vector2(lw, 36)))
				deco.rects.append(Rect2(cell.x, y - 18, lw, 36))
				deco.rects.append(Rect2(cell.x + 360 - lw, y - 18, lw, 36))
				b.teleport(c + Vector2(0, 100))
				b.squeeze_input = true
				b.set_target(c + Vector2(0, -120))
			3:
				cw.add_solid(Geo.rect(c + Vector2(0, -95), Vector2(220, 40)), null, 0.4)
				deco.rects.append(Rect2(c + Vector2(-110, -115), Vector2(220, 40)))
				b.teleport(c + Vector2(0, 90))
				b.apply_impulse(Vector2(0, -1700))
			4:
				b.in_safe_zone = true
			7:
				b.teleport(c + Vector2(0, 110))
				b.set_target(c + Vector2(0, -200))
		var lab := Label.new()
		lab.text = labels[i]
		lab.position = cell + Vector2(0, 280)
		lab.size = Vector2(360, 24)
		lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lab.add_theme_color_override("font_color", Color("4a2040"))
		root.add_child(lab)
		cases.append([b, cw, frames[i]])
	deco.queue_redraw()
	for f in shot_frame:
		for k in cases.size():
			var cs: Array = cases[k]
			var start: int = shot_frame - cs[2]
			if f == start and k == 5:
				cs[0].play_spawn()
			if f == start and k == 6:
				cs[0].play_death()
			if f >= start:
				cs[0].step(1.0 / 60.0, cs[1])
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out)
	print("saved ", out)
	quit(0)
