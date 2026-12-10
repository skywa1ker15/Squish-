extends SceneTree
## Visual/FX module tests: theme style completeness, backgrounds, overlay, particle pools, previews.
## godot --headless --path . --fixed-fps 60 -s res://tests/test_fx.gd

const U := preload("res://scripts/fx/fx_util.gd")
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
	await _test_variants()
	await _test_weather()
	await _test_overlay_v12()
	await _test_fx_v12()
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


# ---------------------------------------------------------------- v1.2: time-of-day variants
func _test_variants() -> void:
	Tuning.quality = 2
	var bg := GameBackground.new()
	get_root().add_child(bg)
	await frames(2)
	check(bg.has_method("set_variant") and bg.has_method("variant_count") and bg.has_method("set_weather"), "GameBackground exposes set_variant / variant_count / set_weather")
	check(bg.variant_count() == 4 and ThemeStyles.variant_count() == 4, "4 variants (dawn/day/dusk/night)")
	var uni_keys := ["c_top", "c_bottom", "c_accent", "c_accent2", "c_land", "c_rim", "sky_body", "body_col", "glow_col", "stars", "lights", "c_fog", "tint"]
	var all_ok := true
	var distinct := true
	var night_darker := true
	for id in ThemeStyles.IDS:
		var dv := ThemeStyles.default_variant(id)
		if dv < 0 or dv > 3:
			all_ok = false
		var tops: Array = []
		for v in 4:
			var vp: Dictionary = ThemeStyles.variant_params(id, v)
			for k in uni_keys:
				if not vp.has(k):
					all_ok = false
			tops.append([vp.c_top, vp.c_bottom, vp.c_accent])
		for a in 4:
			for b in range(a + 1, 4):
				var dsum := 0.0
				for j in 3:
					var ca: Color = tops[a][j]
					var cb: Color = tops[b][j]
					dsum += absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b)
				if dsum < 0.25:
					distinct = false
		var day: Dictionary = ThemeStyles.variant_params(id, 1)
		var night: Dictionary = ThemeStyles.variant_params(id, 3)
		if (night.c_top as Color).get_luminance() > (day.c_top as Color).get_luminance() + 0.02:
			night_darker = false
		if float(night.stars) < float(day.stars):
			night_darker = false
	check(all_ok, "every theme has 4 complete variant parameter sets + a valid default")
	check(distinct, "variant skies are distinct per theme")
	check(night_darker, "night is darker + starrier than day for every theme")
	# shader takes every uniform the variants drive
	var code: String = (load("res://assets/shaders/background.gdshader") as Shader).code
	var missing := ""
	for k in U.VARIANT_UNIFORMS:
		if not code.contains("uniform") or not code.contains(" " + String(k) + " "):
			missing += String(k) + " "
	check(missing == "", "background shader declares every variant uniform %s" % missing)
	# per theme: instant set + smooth transition into each variant
	var trans_ok := true
	var inst_ok := true
	for id in ThemeStyles.IDS:
		bg.set_variant(-1, true)
		bg.set_theme(id, true)
		await frames(1)
		if bg.get_variant() != ThemeStyles.default_variant(id):
			inst_ok = false
		for v in 4:
			bg.set_variant(v, true)
			if bg.get_variant() != v or bg.is_variant_transitioning():
				inst_ok = false
			var m: ShaderMaterial = bg._sv_mat[bg._ci]
			var want: Color = ThemeStyles.variant_params(id, v).c_top
			var got: Color = m.get_shader_parameter("c_top")
			if not got.is_equal_approx(want):
				inst_ok = false
		bg.set_variant(0, true)
		bg.set_variant(3)
		await frames(3)
		if not bg.is_variant_transitioning():
			trans_ok = false
	check(inst_ok, "instant set_variant applies uniforms for all 10 themes x 4 variants")
	check(trans_ok, "set_variant transitions smoothly (not instantly) for all themes")
	# the transition lerps through intermediate colours and lands exactly
	bg.set_theme("candy", true)
	bg.set_variant(1, true)
	var c_day: Color = ThemeStyles.variant_params("candy", 1).c_top
	var c_night: Color = ThemeStyles.variant_params("candy", 3).c_top
	bg.set_variant(3)
	await frames(60)
	var mid: Color = (bg._sv_mat[bg._ci] as ShaderMaterial).get_shader_parameter("c_top")
	check(not mid.is_equal_approx(c_day) and not mid.is_equal_approx(c_night), "mid-transition sky is in between")
	await frames(130)
	var end: Color = (bg._sv_mat[bg._ci] as ShaderMaterial).get_shader_parameter("c_top")
	check(end.is_equal_approx(c_night) and not bg.is_variant_transitioning(), "transition lands on the target variant")
	check(bg.variant_name(3) == "night" and bg.variant_name(0) == "dawn", "variant names")
	bg.set_variant(-1, true)
	check(bg.get_variant() == ThemeStyles.default_variant("candy"), "set_variant(-1) = the theme's default")
	bg.set_variant(99, true)
	check(bg.get_variant() == 3, "out-of-range variants clamp")
	# variant survives theme changes (endless keeps the time of day across zones)
	bg.set_variant(0, true)
	bg.set_theme("ocean", true)
	await frames(2)
	check(bg.get_variant() == 0 and ((bg._sv_mat[bg._ci] as ShaderMaterial).get_shader_parameter("c_top") as Color).is_equal_approx(ThemeStyles.variant_params("ocean", 0).c_top), "chosen variant persists across set_theme")
	bg.queue_free()
	await frames(2)



# ---------------------------------------------------------------- v1.2: weather
func _test_weather() -> void:
	Tuning.quality = 2
	var bg := GameBackground.new()
	get_root().add_child(bg)
	bg.set_theme("jungle", true)
	await frames(2)
	var w: Node2D = bg._weather
	check(w != null and w.get_child_count() == 1, "weather layer = 1 node + 1 Glow child (<= 2 draw calls)")
	check(not w.visible and bg.get_weather() == "", "clear weather is hidden (0 draw calls)")
	var ids: Array = bg.weather_ids()
	for k in ["rain", "snow", "embers", "bubbles", "leaves", "fireflies", "fog", "stardust"]:
		check(ids.has(k), "weather id %s supported" % k)
	var hi := {}
	for k in ["rain", "snow", "embers", "bubbles", "leaves", "fireflies", "fog", "stardust"]:
		bg.set_weather(k)
		var t0 := 0
		while w.kind != k and t0 < 200:
			await process_frame
			t0 += 1
		await frames(80)
		hi[k] = w.particle_count()
		var inside := 0
		for i in w._n:
			if w.area.grow(300.0).has_point(w._p[i]):
				inside += 1
		check(w.kind == k and w.fade() > 0.95 and w.visible, "%s fades in" % k)
		check(hi[k] > 0 and hi[k] <= w.MAX_N and inside == w._n, "%s: %d particles, all near the screen" % [k, hi[k]])
	# fog drives the background shader's fog banks, and fades with the layer
	bg.set_weather("fog")
	await frames(90)
	check(float((bg._sv_mat[bg._ci] as ShaderMaterial).get_shader_parameter("fog")) > 0.9, "fog weather drives the shader fog uniform")
	bg.set_weather("")
	await frames(90)
	check(float((bg._sv_mat[bg._ci] as ShaderMaterial).get_shader_parameter("fog")) < 0.01, "fog uniform fades out with the weather")
	check(not w.visible and w.particle_count() == 0, "weather off -> hidden again")
	# cross-fade: old weather fades out before the new one fades in
	bg.set_weather("snow")
	await frames(90)
	bg.set_weather("rain")
	await frames(4)
	check(w.kind == "snow" and w.fade() < 1.0 and bg.get_weather() == "rain", "changing weather fades the old one out first")
	await frames(120)
	check(w.kind == "rain" and w.fade() > 0.95, "...then fades the new one in")
	# wind gusts are bounded and feed the shader
	var wmin := 1.0
	var wmax := -1.0
	for i in 240:
		wmin = minf(wmin, bg.get_wind())
		wmax = maxf(wmax, bg.get_wind())
		await process_frame
	check(wmin >= -1.0 and wmax <= 1.0, "wind stays in -1..1 (%.2f..%.2f)" % [wmin, wmax])
	# quality scaling
	Tuning.quality = 0
	bg.set_weather("")
	await frames(90)
	bg.set_weather("snow")
	await frames(90)
	var lo: int = w.particle_count()
	check(lo > 0 and lo <= int(hi["snow"] * 0.5), "quality 0 weather is visibly cheaper (%d vs %d)" % [lo, hi["snow"]])
	Tuning.quality = 2
	bg.set_weather("bogus")
	await frames(90)
	check(bg.get_weather() == "" and not w.visible, "unknown weather id = clear")
	# weather follows theme changes (tint) and survives them
	bg.set_weather("leaves")
	await frames(60)
	bg.set_theme("candy", true)
	await frames(2)
	check(bg.get_weather() == "leaves" and w.visible, "weather persists across set_theme")
	bg.queue_free()
	await frames(2)


# ---------------------------------------------------------------- v1.2: overlay
func _test_overlay_v12() -> void:
	var ov := ScreenOverlay.new()
	get_root().add_child(ov)
	await frames(2)
	ov.boss_warning()
	await frames(3)
	var s: Dictionary = ov.get_state()
	check(s.warn > 0.0 and s.visible, "boss_warning activates the overlay")
	check(ov._edge_px > 0.0, "boss_warning alone draws edge strips only (cheap)")
	check(float(ov._mat.get_shader_parameter("warn")) > 0.0, "boss_warning drives the shader")
	ov.level_complete()
	await frames(2)
	s = ov.get_state()
	check(s.sweep >= 0.0 and ov._edge_px < 0.0, "level_complete sweeps the full screen")
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 2700:
		await process_frame
	s = ov.get_state()
	check(s.sweep < 0.0 and s.warn == 0.0 and not s.visible, "level_complete + boss_warning finish and hide")
	ov.boss_warning(0.5)
	ov.level_complete()
	ov.reset()
	check(not ov.get_state().visible, "reset clears sweep + warning")
	ov.queue_free()
	await frames(2)


# ---------------------------------------------------------------- v1.2: new FX APIs
func _test_fx_v12() -> void:
	Tuning.quality = 2
	var fx := FxLayer.new()
	get_root().add_child(fx)
	await frames(1)
	var p := Vector2(360, 640)
	for k in ["flare", "ray", "smoke", "coin"]:
		check(FxLayer.KIND_IDS.has(k), "particle kind %s registered" % k)
	var one_shots := {
		"powerup_pickup": func() -> void: fx.powerup_pickup(p, Color("6fe2ff")),
		"giant_stomp": func() -> void: fx.giant_stomp(p),
		"star_burst": func() -> void: fx.star_burst(p),
		"finish_line_burst": func() -> void: fx.finish_line_burst(900.0),
		"boss_hit": func() -> void: fx.boss_hit(p, Color("ff5a5a")),
		"boss_explode": func() -> void: fx.boss_explode(p, Color("b46bff")),
	}
	for name in one_shots:
		fx.clear()
		(one_shots[name] as Callable).call()
		await frames(2)
		check(fx.particle_count() >= 10 and not fx.is_idle(), "%s spawns an effect (%d particles, %d rings)" % [name, fx.particle_count(), fx._rings.size()])
		await frames(200)
		check(fx.is_idle(), "%s drains to idle" % name)
	# boss_explode chains: more explosions arrive after the first hit
	fx.clear()
	fx.boss_explode(p, Color.RED)
	await frames(2)
	var first := fx._rings.size()
	await frames(60)
	check(fx._rings.size() >= 2 and fx.particle_count() > 40, "boss_explode: chained blasts + final burst (%d rings, %d parts, first %d)" % [fx._rings.size(), fx.particle_count(), first])
	await frames(240)
	check(fx.is_idle(), "boss_explode fully drains")
	# coin_fly: pooled, arrives, signals, drains
	fx.clear()
	var arrived := [0]
	var last_pos := [Vector2.ZERO]
	fx.coin_arrived.connect(func(pos: Vector2) -> void:
		arrived[0] += 1
		last_pos[0] = pos)
	fx.coin_fly(Vector2(100, 1100), Vector2(640, 60), 10)
	check(fx.coin_count() == 10, "coin_fly spawns n coins (%d)" % fx.coin_count())
	await frames(20)
	check(fx.coin_count() > 0 and arrived[0] < 10, "coins are in flight")
	await frames(120)
	check(arrived[0] == 10 and last_pos[0] == Vector2(640, 60) and fx.coin_count() == 0, "every coin arrives + signals coin_arrived(to) (%d)" % arrived[0])
	fx.coin_fly(p, p + Vector2(10, 0), 500)
	check(fx.coin_count() <= 24, "coin_fly clamps n (%d)" % fx.coin_count())
	for i in 10:
		fx.coin_fly(p, Vector2(0, 0), 24)
	check(fx.coin_count() <= FxLayer.MAX_COINS, "coin pool capped (%d)" % fx.coin_count())
	await frames(200)
	check(fx.coin_count() == 0, "coin pool drains")
	await frames(120)
	check(fx.is_idle(), "coins leave no residue")
	# per-frame slot APIs: one slot per call per frame, no allocations, fade out when calls stop
	fx.clear()
	var nparts0 := fx.particle_count()
	for i in 40:
		fx.shield_bubble(p, 60.0, 1.0)
		fx.shield_bubble(p + Vector2(200, 0), 50.0, 0.2)
		fx.magnet_field(p, 120.0)
		fx.ghost_trail(p + Vector2(float(i) * 6.0, 0.0), Color("ff6fa8"), 40.0)
		fx.ghost_trail(p + Vector2(-float(i) * 6.0, 0.0), Color("6fe2ff"), 40.0)
		await process_frame
	check(fx._sh_al[0] > 0.9 and fx._sh_al[1] > 0.9 and fx._sh_pos[1].x > p.x + 150.0, "shield_bubble drives one slot per blob")
	check(fx._sh_al[2] == 0.0, "unused shield slot stays off")
	check(fx._mg_al[0] > 0.9 and fx._mg_r[0] == 120.0, "magnet_field slot active")
	check(fx._gh_al[0] > 0.9 and fx._gh_al[1] > 0.9 and fx._gh_fill[0] >= 5, "ghost_trail keeps a per-blob echo history (%d)" % fx._gh_fill[0])
	check(fx._rings.is_empty() and fx.particle_count() - nparts0 <= 30, "slot APIs draw from state (no ring / particle spam: %d)" % fx.particle_count())
	for i in 10:
		fx.shield_bubble(p, 60.0)
		await process_frame
	check(fx._mg_al[0] < 0.95 and fx._sh_al[0] > 0.9, "magnet fades when its calls stop while shield continues")
	await frames(90)
	check(fx._sh_al[0] == 0.0 and fx._mg_al[0] == 0.0 and fx._gh_al[0] == 0.0 and fx._gh_al[1] == 0.0, "shield / magnet / ghost fade out when calls stop")
	await frames(90)
	check(fx.is_idle(), "slot APIs leave the layer idle")
	for i in 5:
		for k in 6:
			fx.shield_bubble(p, 40.0)
		await process_frame
	check(fx._sh_al.size() == FxLayer.MAX_SLOTS, "extra per-frame calls beyond MAX_SLOTS are ignored")
	fx.clear()
	check(fx._sh_al[0] == 0.0 and fx.coin_count() == 0 and fx.is_idle(), "clear() resets slots + coins")
	# upgraded effects keep layering inside the budget
	fx.collect_effect("pop", p, Color("5ef2d0"), true)
	fx.death_explosion(p, Color("ff6fa8"), Color("5ab8ff"))
	fx.celebrate(p, 4)
	check(fx.particle_count() <= FxLayer.MAX_PARTICLES, "upgraded effects respect the pool")
	await frames(240)
	check(fx.is_idle(), "upgraded effects drain")
	# quality 0 is visibly cheaper for the new effects too
	fx.clear()
	fx.boss_hit(p, Color.RED)
	fx.star_burst(p)
	var n_hi := fx.particle_count()
	fx.clear()
	Tuning.quality = 0
	fx.boss_hit(p, Color.RED)
	fx.star_burst(p)
	var n_lo := fx.particle_count()
	check(n_lo > 0 and n_lo < n_hi, "quality 0 trims new effects (%d vs %d)" % [n_lo, n_hi])
	Tuning.quality = 2
	check(fx.get_child_count() == 2, "FxLayer still = body + Glow + Text (no new canvas items)")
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
