extends SceneTree
## Focused FX perf: background per theme, overlay idle/active, FX spam. Prints wall ms + draw calls per phase.
## timeout 300 xvfb-run -a -s "-screen 0 720x1280x24" godot --path . --rendering-driver opengl3 --resolution 720x1280 --fixed-fps 60 -s res://tests/shot_fx_perf.gd [-- q=<0|1|2> themes...]

var bg: GameBackground
var ov: ScreenOverlay
var fx: FxLayer
var _t := 0.0


func _initialize() -> void:
	await process_frame
	var args: Array = Array(OS.get_cmdline_user_args())
	var ids: Array = []
	for a in args:
		if String(a) == "split":
			continue
		if String(a).begins_with("q="):
			Tuning.quality = int(String(a).substr(2))
		else:
			ids.append(a)
	if ids.is_empty():
		ids = ThemeStyles.IDS
	print("FXPERF quality=%d" % Tuning.quality)
	for i in 20:
		await process_frame
	await _measure("empty", 1.5)
	bg = GameBackground.new()
	get_root().add_child(bg)
	var tot := 0.0
	for id in ids:
		bg.set_theme(id, true)
		for i in 10:
			await _tick()
		tot += await _measure("bg_" + id, 1.5)
	print("FXPERF bg_average wall=%.2fms" % (tot / float(ids.size())))
	if args.has("split"):
		# cost breakdown on the last theme: sprites hidden / theme render frozen (composite only)
		for c in bg.get_children():
			if c is Control and c.has_meta("amb"):
				(c as Control).visible = false
		await _measure("split_no_sprites", 1.5)
		for c in bg.get_children():
			if c is SubViewport:
				(c as SubViewport).render_target_update_mode = SubViewport.UPDATE_DISABLED
		await _measure("split_composite_only", 1.5)
		quit(0)
		return
	bg.set_theme("candy", true)
	ov = ScreenOverlay.new()
	get_root().add_child(ov)
	ov.set_theme("candy")
	await _measure("bg+overlay_idle", 1.5)
	ov.set_slowmo(1.0)
	ov.set_safe(1.0)
	await _measure("bg+overlay_slowmo_safe", 1.5)
	ov.set_slowmo(0.0)
	ov.set_safe(0.0)
	for i in 30:
		await _tick()
	fx = FxLayer.new()
	get_root().add_child(fx)
	await _measure("bg+ov+fx_spam", 3.0, true)
	if fx.has_method("fever_aura"):
		for i in 60:
			await _tick()
		await _measure("fever_ref_idle", 2.0)
		bg.set_fever(true)
		for i in 60:
			await _tick()
		await _measure("fever_bg", 2.0)
		ov.set_fever(1.0)
		for i in 60:
			await _tick()
		await _measure("fever_bg+ov", 2.0)
		await _measure("fever_bg+ov+aura", 2.0)
		await _measure("bg+ov+fx_spam_fever", 2.0, true)
		bg.set_fever(false)
		ov.set_fever(0.0)
	for i in 10:
		await _tick()
	bg.set_theme("ocean", false)
	await _measure("theme_crossfade", 1.0)
	print("FXPERF DONE")
	quit(0)


func _tick() -> void:
	_t += 1.0 / 60.0
	if bg != null:
		bg.set_scroll(_t * 300.0, 0.7)
	await process_frame


func _measure(label: String, seconds: float, spam: bool = false) -> float:
	var n := int(seconds * 60)
	var wall := 0.0
	var dc := 0.0
	var worst := 0.0
	var proc := 0.0
	var last := Time.get_ticks_usec()
	var pts := Vector2(360, 640)
	for i in n:
		if fx != null and fx.has_method("fever_aura") and (label.ends_with("fever") or label.ends_with("aura")):
			fx.fever_aura(Vector2(360, 900), 60.0)
			fx.fever_aura(Vector2(260, 700), 50.0)
		if spam and fx != null:
			if i % 6 == 0:
				fx.collect_effect(["pop", "stars", "confetti", "fireworks"][(i / 6) % 4], pts + Vector2(randf_range(-250, 250), randf_range(-400, 400)), Color("5ef2d0"), i % 24 == 0)
			if i % 40 == 0:
				fx.celebrate(pts, 2)
				fx.splash(pts + Vector2(0, 300), Vector2.UP, Color("ff6fa8"), 1.2)
				fx.float_text(pts, "+50", Color("ffd23f"), 46, 0.9)
		await _tick()
		var now := Time.get_ticks_usec()
		var w := float(now - last) / 1000.0
		last = now
		wall += w
		worst = maxf(worst, w)
		proc += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
		dc += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	print("FXPERF %-24s wall=%.2fms worst=%.1fms process=%.2fms drawcalls=%.0f" % [label, wall / n, worst, proc / n, dc / n])
	return wall / n
