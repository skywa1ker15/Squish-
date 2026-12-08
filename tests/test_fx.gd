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
	await _test_fx_new()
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


func _holders(bg: GameBackground) -> Array:
	var out: Array = []
	for c in bg.get_children():
		if c is Control and c.has_meta("amb") and not c.is_queued_for_deletion():
			out.append(c)
	return out


func _live_svs(bg: GameBackground) -> int:
	var n := 0
	for c in bg.get_children():
		if c is SubViewport and (c as SubViewport).render_target_update_mode != SubViewport.UPDATE_DISABLED:
			n += 1
	return n


func _test_background() -> void:
	var bg := GameBackground.new()
	get_root().add_child(bg)
	await frames(2)
	check(bg.layer == -10, "background layer -10")
	var fg_ok := true
	var ev_ok := true
	for id in ThemeStyles.IDS:
		bg.set_theme(id, false)
		check(bg.is_transitioning() or id == "candy", "set_theme(%s) starts the cross-wipe" % id)
		for i in 20:
			bg.set_scroll(float(i) * 6.0, 1.0)
			await process_frame
		check(bg.theme_id == id, "background switched to %s" % id)
		var hs := _holders(bg)
		var fg: Node2D = (hs[hs.size() - 1] as Control).get_meta("fg")
		if fg.near_count() <= 0 or fg.near_count() > fg.MAX_NEAR:
			fg_ok = false
		fg.trigger_event()
		await frames(2)
		if fg.active_agents() <= 0:
			ev_ok = false
	check(fg_ok, "every theme has a near parallax layer within budget")
	check(ev_ok, "every theme has a creature / event fly-by")
	await frames(70)
	var holders := _holders(bg)
	var amb_max := 0
	for c in holders:
		var amb: Node2D = c.get_meta("amb")
		amb_max = maxi(amb_max, amb.particle_count())
	check(holders.size() == 1, "cross-fade leaves exactly one background (%d)" % holders.size())
	check(not bg.is_transitioning(), "transition finished after ~1 s")
	check(amb_max > 0 and amb_max <= 68, "ambient particle count within budget (%d)" % amb_max)
	check(_live_svs(bg) == 1, "only the current theme renders when idle (%d)" % _live_svs(bg))
	# beat pulse + fever
	bg.pulse(1.0)
	bg.set_fever(true)
	await frames(30)
	check(bg.is_fever() and bg._fever > 0.5, "fever fades in (%.2f)" % bg._fever)
	check(bg._pulse < 0.6, "pulse decays (%.2f)" % bg._pulse)
	bg.set_fever(false)
	await frames(80)
	check(bg._fever == 0.0 and bg._pulse == 0.0, "fever + pulse settle back to 0")
	# hidden background stops rendering its SubViewports
	bg.visible = false
	await frames(1)
	check(_live_svs(bg) == 0, "hidden background renders nothing")
	bg.visible = true
	await frames(1)
	check(_live_svs(bg) == 1, "shown again renders the theme")
	# quality scaling: low quality ~40 % ambient particles, lower background resolution
	var amb0: Node2D = (_holders(bg)[0] as Control).get_meta("amb")
	var n_hi: int = amb0.particle_count()
	var sv_hi: Vector2i = (bg.get_child(0) as SubViewport).size
	Tuning.quality = 0
	await frames(3)
	var n_lo: int = amb0.particle_count()
	var sv_lo: Vector2i = (bg.get_child(0) as SubViewport).size
	check(n_lo <= int(ceil(n_hi * 0.5)) and n_lo >= 4, "quality 0 scales ambient particles (%d -> %d)" % [n_hi, n_lo])
	check(sv_lo.x < sv_hi.x and sv_hi.x <= int(ceil(bg._view.x * 0.5)), "background renders at reduced resolution (%s -> %s)" % [sv_hi, sv_lo])
	Tuning.quality = 2
	await frames(2)
	bg.set_theme("lava", true)
	await frames(2)
	check(_holders(bg).size() == 1 and not bg.is_transitioning(), "instant theme change")
	bg.queue_free()
	await frames(2)


func _test_overlay() -> void:
	var ov := ScreenOverlay.new()
	get_root().add_child(ov)
	await frames(2)
	check(ov.layer == 5, "overlay layer 5")
	var all_ignore := true
	var screen_reads := false
	for c in ov.get_children():
		if c is Control and (c as Control).mouse_filter != Control.MOUSE_FILTER_IGNORE:
			all_ignore = false
		if c is CanvasItem and (c as CanvasItem).material is ShaderMaterial:
			var code: String = ((c as CanvasItem).material as ShaderMaterial).shader.code
			if code.contains("hint_screen_texture") or code.contains("SCREEN_TEXTURE"):
				screen_reads = true
	check(all_ignore, "overlay controls ignore the mouse")
	check(not screen_reads, "overlay never reads the screen texture")
	check(ov.get_children().size() == 1, "overlay is a single pass (%d nodes)" % ov.get_children().size())
	check(not ov.get_state().visible, "idle overlay is hidden (0 draw calls)")
	ov.flash(Color(1, 1, 1, 0.8), 0.2)
	ov.damage_pulse()
	ov.set_slowmo(1.0)
	ov.set_safe(1.0)
	ov.set_fever(1.0)
	ov.zone_wipe(Color("5ef2d0"))
	ov.set_theme("galaxy")
	await frames(5)
	var s: Dictionary = ov.get_state()
	check(s.damage > 0.0 and s.flash > 0.0 and s.slowmo > 0.0 and s.visible, "overlay effects active + visible")
	check(s.wipe >= 0.0 and s.fever > 0.0, "zone wipe + fever rim running")
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 1000:
		await process_frame
	s = ov.get_state()
	check(s.damage == 0.0 and s.flash == 0.0, "damage + flash decay on real time")
	check(s.slowmo > 0.95 and s.safe > 0.95 and s.fever > 0.95, "slowmo/safe/fever follow targets")
	check(s.wipe < 0.0, "zone wipe finishes")
	ov.set_slowmo(0.0)
	ov.set_safe(0.0)
	ov.set_fever(0.0)
	t0 = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 600:
		await process_frame
	check(not ov.get_state().visible, "overlay hides itself once everything faded")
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


func _test_fx_new() -> void:
	var fx := FxLayer.new()
	get_root().add_child(fx)
	await frames(1)
	var p := Vector2(360, 640)
	check(FxLayer.KIND_IDS.has("streak") and FxLayer.KIND_IDS.has("chunk"), "new particle kinds registered")
	fx.near_miss(p)
	check(fx.particle_count() >= 8 and fx._rings.size() >= 2, "near_miss: speed lines + shockwave (%d)" % fx.particle_count())
	fx.clear()
	fx.dash_burst(p, Vector2(0.3, -1.0), Color("ff6fa8"))
	var sq_ring := false
	for r in fx._rings:
		if float(r.sq) < 1.0:
			sq_ring = true
	check(fx.particle_count() >= 15 and sq_ring, "dash_burst: directional shockwave + streaks + goo (%d)" % fx.particle_count())
	fx.dash_burst(p, Vector2.ZERO, Color.WHITE)
	fx.clear()
	fx.smash(p, Color("7dffc4"))
	var chunks := 0
	for i in FxLayer.MAX_PARTICLES:
		if fx._life[i] > 0.0 and fx._kind[i] == FxLayer.K_CHUNK:
			chunks += 1
	check(chunks >= 6 and fx._rings.size() >= 2, "smash: impact debris + double shockwave (%d chunks)" % chunks)
	fx.clear()
	fx.zone_transition(Color("5ef2d0"))
	await frames(40)
	check(fx.particle_count() >= 30, "zone_transition sweeps sparkles down the screen (%d)" % fx.particle_count())
	fx.clear()
	# fever aura: called every frame, must stay ~free (rate-limited sparks, no rings / allocations)
	var maxp := 0
	for i in 120:
		fx.fever_aura(p + Vector2(sin(i * 0.1) * 40.0, 0), 56.0)
		await process_frame
		maxp = maxi(maxp, fx.particle_count())
	check(maxp > 0 and maxp <= 16, "fever_aura is rate limited (max %d live sparks)" % maxp)
	check(fx._rings.is_empty() and fx._aura_a > 0.9, "fever_aura draws from state only")
	await frames(60)
	check(fx._aura_a == 0.0 and fx.is_idle(), "fever aura fades out when calls stop")
	# split blobs: one aura per call per frame
	for i in 20:
		fx.fever_aura(p, 50.0)
		fx.fever_aura(p + Vector2(200, 0), 40.0)
		await process_frame
	check(fx._aura_al[0] > 0.9 and fx._aura_al[1] > 0.9 and fx._aura_pos[1].x > p.x + 150.0, "fever_aura drives one aura per blob")
	fx.clear()
	# fever plough-through: rapid smashes get lighter so the budget stays flat
	fx.smash(p, Color.WHITE)
	var one := fx.particle_count()
	for i in 9:
		fx.smash(p, Color.WHITE)
	check(fx.particle_count() < one * 6, "rapid smashes are budgeted (%d after 10, %d for one)" % [fx.particle_count(), one])
	await frames(70)
	check(fx.particle_count() == 0 and fx._life[0] == 0.0, "dense particle pool drains to empty")
	fx.clear()
	# quality scaling
	fx.celebrate(p, 3)
	var n_hi := fx.particle_count()
	fx.clear()
	Tuning.quality = 0
	fx.celebrate(p, 3)
	var n_lo := fx.particle_count()
	await frames(2)
	check(n_lo > 0 and n_lo <= int(n_hi * 0.5), "quality 0 emits ~40%% particles (%d vs %d)" % [n_lo, n_hi])
	check(not fx._glow.visible, "quality 0 disables the additive glow pass")
	Tuning.quality = 2
	await frames(1)
	check(fx._glow.visible, "glow pass back on at high quality")
	fx.clear()
	# batching: every sprite comes from the shared atlas; text lives on its own child
	check(fx.get_child_count() == 2, "FxLayer = body + Glow + Text canvas items only")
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
