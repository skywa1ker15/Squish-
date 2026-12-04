extends SceneTree
## Overlay states + big FX: damage (lava), safe (aurora), slow-mo + death (galaxy), celebrate 4 (candy).
const OUT := "/tmp/claude-0/s/876931534889/scratchpad/fx/"

func _shot(id: String, what: String) -> void:
	var bg := GameBackground.new()
	get_root().add_child(bg)
	bg.set_theme(id, true)
	var fx := FxLayer.new()
	get_root().add_child(fx)
	var ov := ScreenOverlay.new()
	get_root().add_child(ov)
	ov.set_theme(id)
	for i in 4:
		await process_frame
	var wait := 6
	match what:
		"damage":
			ov.damage_pulse()
			fx.splash(Vector2(360, 900), Vector2.UP, Color("ff6fa8"), 1.4)
			fx.burst(Vector2(360, 900), Color("ff6fa8"), 14, 340.0, 9.0, "circle", 600.0, 0.6)
		"safe":
			ov.set_safe(1.0)
			wait = 30
		"slowmo":
			ov.set_slowmo(1.0)
			fx.death_explosion(Vector2(360, 800), Color("ff6fa8"), Color("ffd1e6"))
			wait = 14
		"celebrate":
			fx.celebrate(Vector2(360, 500), 4)
			ov.flash(Color(1.0, 0.95, 0.6, 0.34), 0.3)
			wait = 24
	for i in wait:
		await process_frame
	get_root().get_texture().get_image().save_png(OUT + "ov_%s.png" % what)
	for n in [bg, fx, ov]:
		n.queue_free()
	await process_frame


func _initialize() -> void:
	await process_frame
	await _shot("lava", "damage")
	await _shot("aurora", "safe")
	await _shot("galaxy", "slowmo")
	await _shot("candy", "celebrate")
	quit(0)
