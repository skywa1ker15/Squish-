extends SceneTree
## Visual/FX module tests: theme style completeness, backgrounds, overlay, particle pools, previews.
## godot --headless --path . --fixed-fps 60 -s res://tests/test_fx.gd

const KEYS := {
	"id": TYPE_STRING, "name": TYPE_STRING, "dark": TYPE_BOOL, "bg_mode": TYPE_INT,
	"bg_top": TYPE_COLOR, "bg_bottom": TYPE_COLOR, "bg_accent": TYPE_COLOR, "bg_accent2": TYPE_COLOR,
	"solid": TYPE_COLOR, "solid_light": TYPE_COLOR, "solid_dark": TYPE_COLOR,
	"hazard": TYPE_COLOR, "hazard_glow": TYPE_COLOR, "warning": TYPE_COLOR,
	"droplet_colors": TYPE_ARRAY, "rare_color": TYPE_COLOR, "text": TYPE_COLOR, "text_outline": TYPE_COLOR,
	"ambient": TYPE_STRING, "ambient_colors": TYPE_ARRAY, "vignette": TYPE_COLOR,
	"obstacle_style": TYPE_STRING, "obstacle_weights": TYPE_DICTIONARY, "music": TYPE_STRING,
}
const OBSTACLE_KINDS := ["block", "wall_gap", "squeeze_gate", "tunnel", "spinner", "blade", "mover", "crusher",
	"pulse_gap", "bouncer", "magnet", "laser", "safe_bubble", "spike_row"]
const EFFECTS := ["pop", "confetti", "stars", "bubbles", "hearts", "fireworks"]

var fails := 0


func check(cond: bool, msg: String) -> void:
	if cond:
		print("PASS ", msg)
	else:
		print("FAIL ", msg)
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func _contrast(a: Color, b: Color) -> float:
	var la := a.srgb_to_linear().get_luminance() + 0.05
	var lb := b.srgb_to_linear().get_luminance() + 0.05
	return maxf(la, lb) / minf(la, lb)


func _initialize() -> void:
	await process_frame
	_test_styles()
	await _test_background()
	await _test_overlay()
	await _test_fx()
	await _test_previews()
	print("FX TESTS DONE: %d failure(s)" % fails)
	quit(1 if fails > 0 else 0)


func _test_styles() -> void:
	var modes := {}
	var ambients := {}
	for id in ThemeStyles.IDS:
		var st: Dictionary = ThemeStyles.get_style(id)
		var missing: Array = []
		for k in KEYS:
			if not st.has(k) or typeof(st[k]) != KEYS[k]:
				missing.append(k)
		check(missing.is_empty(), "style %s has all keys with correct types %s" % [id, missing])
		check(st.id == id and st.obstacle_style == id and st.music == id, "style %s ids consistent" % id)
		modes[st.bg_mode] = true
		ambients[st.ambient] = true
		check((st.droplet_colors as Array).size() >= 3, "style %s has >= 3 droplet colours" % id)
		for k in (st.obstacle_weights as Dictionary):
			check(OBSTACLE_KINDS.has(k), "style %s weight key '%s' is a real obstacle kind" % [id, k])
		var bg_mid: Color = (st.bg_top as Color).lerp(st.bg_bottom, 0.5)
		# hazards must stand out: colour distance from bg + solids
		var hz: Color = st.hazard
		var dist_bg := Vector3(hz.r - bg_mid.r, hz.g - bg_mid.g, hz.b - bg_mid.b).length()
		var dist_solid := Vector3(hz.r - st.solid.r, hz.g - st.solid.g, hz.b - st.solid.b).length()
		check(dist_bg > 0.35 and dist_solid > 0.35, "style %s hazard distinct from bg (%.2f) and solid (%.2f)" % [id, dist_bg, dist_solid])
		check(_contrast(st.text, st.bg_top) >= 3.0, "style %s HUD text contrast vs top bg %.1f" % [id, _contrast(st.text, st.bg_top)])
	check(modes.size() == 10, "10 distinct bg modes")
	check(ambients.size() == 10, "10 distinct ambient kinds")
	# mutation safety
	var a: Dictionary = ThemeStyles.get_style("neon")
	(a.droplet_colors as Array).clear()
	check((ThemeStyles.get_style("neon").droplet_colors as Array).size() >= 3, "get_style returns independent copies")
	check(ThemeStyles.get_style("nope").id == "candy", "unknown theme falls back to candy")


func _test_background() -> void:
	var bg := GameBackground.new()
	get_root().add_child(bg)
	await frames(2)
	check(bg.layer == -10, "background layer -10")
	for id in ThemeStyles.IDS:
		bg.set_theme(id, false)
		for i in 20:
			bg.set_scroll(float(i) * 6.0, 1.0)
			await process_frame
		check(bg.theme_id == id, "background switched to %s" % id)
	await frames(70)
	var holders := 0
	var amb_max := 0
	for c in bg.get_children():
		if c is Control and not c.is_queued_for_deletion():
			holders += 1
			var amb: Node2D = c.get_meta("amb")
			amb_max = maxi(amb_max, amb.particle_count())
	check(holders == 1, "cross-fade leaves exactly one background (%d)" % holders)
	check(amb_max > 0 and amb_max <= 68, "ambient particle count within budget (%d)" % amb_max)
	bg.set_theme("lava", true)
	await frames(2)
	bg.queue_free()
	await frames(2)


func _test_overlay() -> void:
	var ov := ScreenOverlay.new()
	get_root().add_child(ov)
	await frames(2)
	check(ov.layer == 5, "overlay layer 5")
	var all_ignore := true
	for c in ov.get_children():
		if c is Control and (c as Control).mouse_filter != Control.MOUSE_FILTER_IGNORE:
			all_ignore = false
	check(all_ignore, "overlay controls ignore the mouse")
	ov.flash(Color(1, 1, 1, 0.8), 0.2)
	ov.damage_pulse()
	ov.set_slowmo(1.0)
	ov.set_safe(1.0)
	ov.set_theme("galaxy")
	await frames(5)
	var s: Dictionary = ov.get_state()
	check(s.damage > 0.0 and s.flash > 0.0 and s.slowmo > 0.0, "overlay effects active")
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 900:
		await process_frame
	s = ov.get_state()
	check(s.damage == 0.0 and s.flash == 0.0, "damage + flash decay on real time")
	check(s.slowmo > 0.95 and s.safe > 0.95, "slowmo/safe follow targets")
	ov.set_slowmo(0.0)
	ov.reset()
	check(ov.get_state().slowmo == 0.0, "overlay reset")
	ov.queue_free()
	await frames(2)


func _test_fx() -> void:
	var fx := FxLayer.new()
	get_root().add_child(fx)
	await frames(1)
	var p := Vector2(360, 640)
	for e in EFFECTS:
		fx.collect_effect(e, p, Color("5ef2d0"), false)
		fx.collect_effect(e, p, Color("5ef2d0"), true)
		await frames(2)
		check(fx.particle_count() > 0, "collect effect %s spawns particles" % e)
	for lvl in range(1, 5):
		fx.celebrate(p, lvl)
		await frames(3)
	fx.death_explosion(p, Color("ff6fa8"), Color("5ab8ff"))
	fx.splash(p, Vector2.UP, Color("ff6fa8"), 1.5)
	fx.splash(p, Vector2.ZERO, Color("ff6fa8"), 0.1)
	fx.ring(p, Color.WHITE)
	for k in ["circle", "star", "goo", "spark", "heart", "confetti", "bubble", "square", "sparkle", "unknown"]:
		fx.burst(p, Color.ORANGE, 10, 300.0, 8.0, k, 400.0, 0.5)
	fx.float_text(Vector2(5, 300), "+50", Color("ffd23f"), 46, 0.8)
	fx.float_text(p, "COMBO x10!", Color.WHITE, 52, 1.0)
	var max_seen := 0
	for i in 40:
		for j in 8:
			fx.collect_effect(EFFECTS[(i + j) % EFFECTS.size()], p + Vector2(j * 10, i), Color.RED, j % 2 == 0)
		await process_frame
		max_seen = maxi(max_seen, fx.particle_count())
	check(max_seen <= FxLayer.MAX_PARTICLES, "particle cap respected (max %d <= %d)" % [max_seen, FxLayer.MAX_PARTICLES])
	check(max_seen >= FxLayer.MAX_PARTICLES - 20, "pool fills under spam then recycles (%d)" % max_seen)
	check(fx._rings.size() <= FxLayer.MAX_RINGS and fx._splats.size() <= FxLayer.MAX_SPLATS and fx._texts.size() <= FxLayer.MAX_TEXTS, "ring/splat/text pools capped")
	# floating text rises
	fx.clear()
	fx.float_text(Vector2(360, 600), "+10", Color.WHITE, 34, 0.9)
	await frames(10)
	var ty: float = fx._texts[0].p.y if not fx._texts.is_empty() else 600.0
	check(ty < 595.0, "floating text rises (y=%.1f)" % ty)
	check(fx._texts[0].p.x == 360.0 if not fx._texts.is_empty() else false, "floating text stays centred")
	fx.float_text(Vector2(2, 600), "MEGA COMBO", Color.WHITE, 40, 0.5)
	check(fx._texts[1].p.x > 50.0, "floating text clamped inside the screen")
	await frames(150)
	check(fx.is_idle(), "all effects expire")
	fx.clear()
	check(fx.particle_count() == 0, "clear empties the pool")
	fx.queue_free()
	await frames(2)


func _test_previews() -> void:
	var box := Control.new()
	box.size = Vector2(720, 1280)
	get_root().add_child(box)
	var tps: Array = []
	for id in ThemeStyles.IDS:
		var tp := ThemePreview.new()
		tp.set_theme_id(id)
		tp.custom_minimum_size = Vector2(200, 280)
		tp.size = Vector2(200, 280)
		box.add_child(tp)
		tps.append(tp)
	for e in EFFECTS:
		var ep := EffectPreview.new()
		ep.set_effect_id(e)
		ep.size = Vector2(180, 180)
		box.add_child(ep)
	var seen := {}
	for f in 160:
		await process_frame
		for c in box.get_children():
			if c is EffectPreview and (c.get_child(0) as FxLayer).particle_count() > 0:
				seen[c.effect_id] = true
	check(tps.size() == 10 and (tps[0] as ThemePreview).theme_id == "candy", "theme previews built")
	check(seen.size() == EFFECTS.size(), "effect previews loop their effect (%d/%d)" % [seen.size(), EFFECTS.size()])
	box.queue_free()
	await frames(2)
