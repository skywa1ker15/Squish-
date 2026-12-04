extends SceneTree
## Theme previews (10) + effect previews (6) laid out on a neutral card backdrop.
const OUT := "/tmp/claude-0/s/876931534889/scratchpad/fx/"

func _initialize() -> void:
	await process_frame
	var root := Control.new()
	root.size = Vector2(720, 1280)
	get_root().add_child(root)
	var bg := ColorRect.new()
	bg.color = Color("fde6f0")
	bg.size = Vector2(720, 1280)
	root.add_child(bg)
	for i in 10:
		var tp := ThemePreview.new()
		tp.set_theme_id(ThemeStyles.IDS[i])
		tp.position = Vector2(14 + (i % 4) * 176, 14 + (i / 4) * 250)
		tp.size = Vector2(164, 236)
		root.add_child(tp)
	for i in 6:
		var ep := EffectPreview.new()
		ep.set_effect_id(["pop", "confetti", "stars", "bubbles", "hearts", "fireworks"][i])
		var card := Panel.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("ffffff")
		sb.set_corner_radius_all(24)
		card.add_theme_stylebox_override("panel", sb)
		card.position = Vector2(20 + (i % 3) * 232, 780 + (i / 3) * 240)
		card.size = Vector2(216, 216)
		root.add_child(card)
		ep.position = Vector2(8, 8)
		ep.size = Vector2(200, 200)
		card.add_child(ep)
	var n := int(OS.get_cmdline_user_args()[0]) if OS.get_cmdline_user_args().size() > 0 else 100
	for f in n:
		await process_frame
	get_root().get_texture().get_image().save_png(OUT + "previews_%d.png" % n)
	quit(0)
