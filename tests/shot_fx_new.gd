extends SceneTree
## Close-up sheet of the v1.2 FX APIs (and the upgraded ones) over a theme background.
## ... -s res://tests/shot_fx_new.gd -- <theme> <set: new|upg|ov> <frames>
## new: powerup_pickup, star_burst, boss_hit, shield_bubble, magnet_field, ghost_trail, giant_stomp,
##      boss_explode, coin_fly, finish_line_burst
## upg: celebrate 3, near_miss, dash_burst, smash, fever_aura, zone_transition, splash
## ov:  ScreenOverlay.level_complete (left half of the run) / boss_warning (frames > 60)
const OUT := "/tmp/claude-0/s/876931534889/scratchpad/vfx/fx/"


func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var id: String = args[0] if args.size() > 0 else "galaxy"
	var set_id: String = args[1] if args.size() > 1 else "new"
	var wait := int(args[2]) if args.size() > 2 else 12
	DirAccess.make_dir_recursive_absolute(OUT)
	var bg := GameBackground.new()
	get_root().add_child(bg)
	bg.set_theme(id, true)
	var fx := FxLayer.new()
	get_root().add_child(fx)
	var ov := ScreenOverlay.new()
	get_root().add_child(ov)
	var st: Dictionary = ThemeStyles.get_style(id)
	var drops: Array = st.droplet_colors
	for i in 4:
		await process_frame
	var blob := Color("ff6fa8")
	match set_id:
		"new":
			fx.powerup_pickup(Vector2(130, 170), Color("6fe2ff"))
			fx.star_burst(Vector2(360, 170))
			fx.boss_hit(Vector2(590, 170), Color("ff5a5a"))
			fx.giant_stomp(Vector2(200, 760))
			fx.boss_explode(Vector2(520, 760), Color("b46bff"))
			fx.coin_fly(Vector2(100, 1010), Vector2(640, 60), 10)
			fx.finish_line_burst(1140.0)
		"upg":
			fx.celebrate(Vector2(170, 170), 3)
			fx.near_miss(Vector2(540, 170))
			fx.dash_burst(Vector2(170, 520), Vector2(1, -0.4).normalized(), blob)
			fx.smash(Vector2(540, 520), Color("ffb347"))
			fx.zone_transition(st.accent if st.has("accent") else Color.WHITE)
			fx.splash(Vector2(560, 1230), Vector2.UP, Color("5ab8ff"), 1.4)
			fx.collect_effect("pop", Vector2(130, 1050), drops[0], false)
			fx.collect_effect("stars", Vector2(330, 1050), drops[1 % drops.size()], true)
		"ov":
			# the overlay runs on real time: keep the frame counts small (xvfb frames are slow)
			if wait > 60:
				ov.boss_warning()
				wait -= 60
			else:
				ov.level_complete()
	for f in wait:
		match set_id:
			"new":
				fx.shield_bubble(Vector2(140, 470), 62.0, 1.0)
				fx.magnet_field(Vector2(360, 470), 120.0)
				fx.ghost_trail(Vector2(470 + 200.0 * float(f) / float(maxi(wait, 1)), 470 + 30.0 * sin(f * 0.2)), blob, 40.0)
			"upg":
				fx.fever_aura(Vector2(360, 820), 60.0)
		await process_frame
	get_root().get_texture().get_image().save_png(OUT + "fx_%s_%s_%d.png" % [set_id, id, wait])
	quit(0)
