extends SceneTree
## Close-up of every FX: 6 collect effects (normal row + rare row), celebrate, death, splash, text.
## ... -s res://tests/shot_fx_effects.gd -- <theme> <frames_after_spawn>
const OUT := "/tmp/claude-0/s/876931534889/scratchpad/fx/"

func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var id: String = args[0] if args.size() > 0 else "candy"
	var wait := int(args[1]) if args.size() > 1 else 8
	var bg := GameBackground.new()
	get_root().add_child(bg)
	bg.set_theme(id, true)
	var fx := FxLayer.new()
	get_root().add_child(fx)
	var st: Dictionary = ThemeStyles.get_style(id)
	var drops: Array = st.droplet_colors
	for i in 4:
		await process_frame
	var effects := ["pop", "confetti", "stars", "bubbles", "hearts", "fireworks"]
	for i in 6:
		var p := Vector2(130 + (i % 3) * 230, 150 + (i / 3) * 230)
		fx.collect_effect(effects[i], p, drops[i % drops.size()], false)
		fx.collect_effect(effects[i], p + Vector2(0, 470), drops[i % drops.size()], true)
	if args.size() < 3:
		fx.death_explosion(Vector2(200, 1130), Color("ff6fa8"), Color("ffb3d9"))
	fx.splash(Vector2(560, 1230), Vector2.UP, Color("5ab8ff"), 1.4)
	fx.float_text(Vector2(560, 1060), "+50", st.rare_color, 46, 1.0)
	fx.float_text(Vector2(560, 1130), "COMBO x25!", Color.WHITE, 46, 1.0)
	for f in wait:
		await process_frame
	get_root().get_texture().get_image().save_png(OUT + "eff_%s_%d.png" % [id, wait])
	quit(0)
