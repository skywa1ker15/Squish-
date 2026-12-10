extends SceneTree
## Blob soft-body tests. godot --headless --path . --fixed-fps 60 -s res://tests/test_blob.gd

const BlobScript := preload("res://scripts/blob/blob.gd")

var fails := 0


class Magnet:
	extends RefCounted
	var c := Vector2(360, 500)

	func field_force(p: Vector2) -> Vector2:
		var d := c - p
		var l := maxf(d.length(), 30.0)
		return d / l * minf(90000000.0 / (l * l), 2400.0)


func _initialize() -> void:
	await process_frame
	if DisplayServer.get_name() != "headless":
		await _bench_render()
		quit(0)
		return
	_test_stability()
	_test_recovery()
	_test_squeeze_width()
	_test_slot()
	_test_crush()
	_test_bouncer_and_impact()
	_test_death()
	_test_response()
	_test_variable_dt()
	_test_dash()
	_test_charge()
	_test_fever()
	_test_react()
	_test_danger()
	_test_idle()
	_test_size_mult()
	_test_ghost()
	_test_perf()
	print("RESULT: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(0 if fails == 0 else 1)


func check(cond: bool, name: String, info: String = "") -> void:
	if cond:
		print("PASS ", name, "  ", info)
	else:
		print("FAIL ", name, "  ", info)
		fails += 1


func make_blob(pos: Vector2, r: float = Tuning.BLOB_RADIUS) -> Node2D:
	var b: Node2D = BlobScript.new()
	b.init_blob(pos, r, "classic", "classic")
	return b


func world() -> CollisionWorld:
	var cw := CollisionWorld.new()
	cw.bounds = Rect2(0, 0, 720, 1280)
	return cw


func finite_ok(b: Node2D) -> bool:
	if not b.center.is_finite() or not b.velocity.is_finite():
		return false
	for p in b.points:
		if not p.is_finite():
			return false
	return true


func max_spread(b: Node2D) -> float:
	var m := 0.0
	for p in b.points:
		m = maxf(m, p.distance_to(b.center))
	return m


func _test_stability() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	var b := make_blob(Vector2(360, 700))
	var cw := world()
	var mag := Magnet.new()
	var ok := true
	var worst := 0.0
	var big := 0
	var impacts := [0]
	b.impact.connect(func(_s, _p, _n): impacts[0] += 1)
	var t := 0.0
	for i in 6000:
		var dt := 1.0 / 60.0
		if i % 700 > 600:
			dt = 1.0 / 30.0
		elif i % 900 > 820:
			dt = 1.0 / 120.0
		t += dt
		cw.clear()
		# moving obstacles sweeping through the play area
		var y1 := fmod(t * 260.0, 1500.0) - 100.0
		cw.add_solid(Geo.rect(Vector2(200, y1), Vector2(260, 60)), null, 0.4, Vector2(0, 260))
		cw.add_solid(Geo.rect(Vector2(560, fmod(t * 200.0 + 600.0, 1500.0) - 100.0), Vector2(200, 50), 0.4), null, 0.6, Vector2(0, 200))
		cw.add_solid(Geo.circle(Vector2(360 + sin(t) * 200.0, 900), 50.0), null, 0.9, Vector2(cos(t) * 200.0, 0))
		cw.add_solid(Geo.capsule(Vector2(100, 400), Vector2(300, 460), 18.0))
		cw.add_bouncer(Geo.circle(Vector2(620, 1100), 40.0), Vector2(0, -900))
		if i % 1500 < 700:
			cw.add_field(mag)
		if i % 25 == 0:
			b.apply_impulse(Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * rng.randf_range(0, 2500))
		if i % 40 == 0:
			if rng.randf() < 0.6:
				b.set_target(Vector2(rng.randf_range(-100, 820), rng.randf_range(-100, 1400)))
			else:
				b.release()
		if i % 90 == 0:
			b.squeeze_input = rng.randf() < 0.4
		if i % 300 == 0:
			b.gulp(2.0)
		if i % 500 == 0:
			b.poke(b.center + Vector2(30, 0), 2.0)
		b.step(dt, cw)
		if not finite_ok(b):
			ok = false
			break
		var sp: float = max_spread(b) / b.radius
		worst = maxf(worst, sp)
		if sp > 2.0:
			big += 1
		# keep the test going if it falls off the bottom (game would respawn)
		if b.center.y > 1400.0:
			b.teleport(Vector2(360, 700))
	check(ok, "stability_6000_steps_no_nan", "max spread %.2fR, impacts %d" % [worst, impacts[0]])
	check(worst < 2.8 and big < 120, "stability_bounded_shape", "max spread %.2fR, steps with spread > 2R: %d / 6000" % [worst, big])
	b.free()


func _test_recovery() -> void:
	var b := make_blob(Vector2(360, 640))
	var cw := world()
	for i in 10:
		b.step(1.0 / 60.0, cw)
	# violent deformation: smash one side and stretch the other
	var n: int = b.point_count
	for i in n:
		var d: Vector2 = b.points[i] - b.center
		b._vel[i] += Vector2(-d.x * 30.0, d.y * 12.0) if i < n / 2 else Vector2(d.x * 8.0, -d.y * 25.0)
	for i in 6:
		b.step(1.0 / 60.0, cw)
	var deformed := _shape_error(b)
	for i in 150:
		b.step(1.0 / 60.0, cw)
	var err := _shape_error(b)
	check(deformed > 0.1 and err < 0.06, "shape_recovery", "deformed err %.3f -> after 2.5s %.3f, compression %.3f" % [deformed, err, b.compression()])
	check(absf(b.compression() - 1.0) < 0.06, "area_recovery", "compression %.3f" % b.compression())
	b.free()


func _shape_error(b: Node2D) -> float:
	var e := 0.0
	for i in b.point_count:
		var want: float = b._rest[i].length()
		e = maxf(e, absf(b.points[i].distance_to(b._cpos) - want) / b.radius)
	return e


func _test_squeeze_width() -> void:
	var b := make_blob(Vector2(360, 640))
	var cw := world()
	b.squeeze_input = true
	var w_max_late := 0.0
	for i in 90:
		b.step(1.0 / 60.0, cw)
		if i > 30:
			w_max_late = maxf(w_max_late, b.get_width())
	check(b.get_width() <= 1.15 * b.radius, "squeeze_width", "width %.1f px (<= %.1f), max after 0.5s %.1f" % [b.get_width(), 1.15 * b.radius, w_max_late])
	# driven while squeezed must stay narrow too
	b.set_target(Vector2(360, 300))
	var wd := 0.0
	for i in 40:
		b.step(1.0 / 60.0, cw)
		wd = maxf(wd, b.get_width())
	check(wd <= 1.2 * b.radius, "squeeze_width_driven", "max width while driven %.1f px" % wd)
	b.free()


func _slot_world(gap: float) -> CollisionWorld:
	var cw := world()
	var half := gap * 0.5
	cw.add_solid(Geo.rect(Vector2((360.0 - half) * 0.5, 580), Vector2(360.0 - half, 40)), null, 0.35)
	cw.add_solid(Geo.rect(Vector2(360.0 + half + (360.0 - half) * 0.5, 580), Vector2(360.0 - half, 40)), null, 0.35)
	return cw


func _run_slot(squeezed: bool, x_off: float) -> float:
	var b := make_blob(Vector2(360 + x_off, 820))
	var cw := _slot_world(Tuning.SQUEEZE_GAP)
	b.squeeze_input = squeezed
	for i in 30:
		b.step(1.0 / 60.0, cw)
	var ty := 820.0
	for i in 240:
		ty = maxf(ty - 300.0 / 60.0, 260.0)
		b.set_target(Vector2(360 + x_off * 0.3, ty))
		b.step(1.0 / 60.0, cw)
	var y: float = b.center.y
	var ok := finite_ok(b)
	b.free()
	return y if ok else INF


func _test_slot() -> void:
	var y1 := _run_slot(true, 0.0)
	check(y1 < 520.0, "squeeze_passes_74px_slot", "centre y %.1f (slot at 560..600)" % y1)
	var y2 := _run_slot(true, 18.0)
	check(y2 < 520.0, "squeeze_passes_74px_slot_offcentre", "centre y %.1f" % y2)
	var y3 := _run_slot(false, 0.0)
	check(y3 > 530.0, "unsqueezed_blocked_by_slot", "centre y %.1f" % y3)


func _test_crush() -> void:
	var b := make_blob(Vector2(360, 640))
	var cw := world()
	var min_c := 9.0
	var crushed_time := 0.0
	var max_crushed := 0.0
	var gap := 300.0
	for i in 150:
		var closing := gap > 18.0
		if closing:
			gap = maxf(gap - 260.0 / 60.0, 18.0)
		var v := 130.0 if closing else 0.0
		var lw := 360.0 - gap * 0.5
		cw.clear()
		cw.add_solid(Geo.rect(Vector2(lw * 0.5, 640), Vector2(lw, 500)), null, 0.2, Vector2(v, 0))
		cw.add_solid(Geo.rect(Vector2(720.0 - lw * 0.5, 640), Vector2(lw, 500)), null, 0.2, Vector2(-v, 0))
		b.step(1.0 / 60.0, cw)
		var c: float = b.compression()
		min_c = minf(min_c, c)
		if c < Tuning.CRUSH_RATIO:
			crushed_time += 1.0 / 60.0
			max_crushed = maxf(max_crushed, crushed_time)
		else:
			crushed_time = 0.0
	check(finite_ok(b), "crush_no_nan")
	check(min_c < Tuning.CRUSH_RATIO and max_crushed >= Tuning.CRUSH_TIME, "crush_detected", "min compression %.3f, crushed for %.2fs" % [min_c, max_crushed])
	b.free()
	# not crushed by a normal squeeze through a MIN_GAP passage
	var b2 := make_blob(Vector2(360, 640))
	var cw2 := world()
	var lw2 := 360.0 - Tuning.MIN_GAP * 0.5
	cw2.add_solid(Geo.rect(Vector2(lw2 * 0.5, 640), Vector2(lw2, 300)))
	cw2.add_solid(Geo.rect(Vector2(720.0 - lw2 * 0.5, 640), Vector2(lw2, 300)))
	var mc := 9.0
	for i in 120:
		b2.set_target(Vector2(360, 640 - i * 3.0))
		b2.step(1.0 / 60.0, cw2)
		mc = minf(mc, b2.compression())
	check(mc > Tuning.CRUSH_RATIO + 0.2, "no_false_crush_in_min_gap", "min compression %.3f" % mc)
	b2.free()


func _test_bouncer_and_impact() -> void:
	var b := make_blob(Vector2(360, 900))
	var cw := world()
	cw.add_bouncer(Geo.circle(Vector2(360, 965), 40.0), Vector2(0, -1100))
	var hits: Array = []
	b.impact.connect(func(s, p, n): hits.append([s, p, n]))
	for i in 10:
		b.step(1.0 / 60.0, cw)
	var vy: float = b.velocity.y
	var bounces := hits.size()
	check(vy < -800.0 and bounces == 1, "bouncer_impulse_once", "vy %.0f, impacts %d" % [vy, bounces])
	b.free()
	var b2 := make_blob(Vector2(200, 640))
	var cw2 := world()
	var hits2: Array = []
	b2.impact.connect(func(s, p, n): hits2.append([s, p, n]))
	b2.apply_impulse(Vector2(-1500, 0))
	for i in 30:
		b2.step(1.0 / 60.0, cw2)
	var ok: bool = hits2.size() >= 1 and hits2[0][0] > 220.0 and (hits2[0][2] as Vector2).x > 0.5
	check(ok and b2.velocity.x > 0.0, "wall_impact_and_bounce", "impacts %d, first %.0f px/s, vx after %.0f" % [hits2.size(), hits2[0][0] if hits2.size() > 0 else 0.0, b2.velocity.x])
	var minx := INF
	for p in b2.points:
		minx = minf(minx, p.x)
	check(minx >= -0.01, "wall_containment", "min x %.2f" % minx)
	b2.free()


func _test_death() -> void:
	var b := make_blob(Vector2(360, 640))
	var cw := world()
	var done := [false, 0.0]
	var t := [0.0]
	b.death_finished.connect(func(): done[0] = true; done[1] = t[0])
	b.play_death()
	for i in 60:
		t[0] += 1.0 / 60.0
		b.step(1.0 / 60.0, cw)
		if done[0]:
			break
	check(done[0] and absf(done[1] - 0.7) < 0.06, "death_finished_after_0.7s", "t=%.2f" % done[1])
	b.play_spawn()
	for i in 60:
		b.step(1.0 / 60.0, cw)
	check(not b.dead and absf(b.compression() - 1.0) < 0.1, "respawn_after_death", "compression %.3f" % b.compression())
	b.free()


func _test_perf() -> void:
	var b := make_blob(Vector2(360, 640))
	var cw := world()
	for k in 6:
		cw.add_solid(Geo.rect(Vector2(120 + k * 100, 560 + (k % 2) * 160), Vector2(70, 40)), null, 0.4, Vector2(0, 200))
	cw.add_solid(Geo.circle(Vector2(360, 700), 30.0))
	var n := 2000
	var t0 := Time.get_ticks_usec()
	for i in n:
		b.set_target(Vector2(360 + sin(i * 0.05) * 140.0, 640 + cos(i * 0.07) * 120.0))
		b.step(1.0 / 60.0, cw)
	var us := float(Time.get_ticks_usec() - t0) / n
	print("INFO step cost: %.3f ms per step (dt 1/60 = 2 substeps, %d points, 7 solids nearby)" % [us / 1000.0, b.point_count])
	check(us < 2500.0, "step_cost", "%.3f ms" % (us / 1000.0))
	b.free()


# ---------------------------------------------------------------- responsiveness / personality

## 200 px step response at a given frame dt: [time to 90 %, overshoot px, final error px]
func _step_response(dt: float) -> Vector3:
	var b := make_blob(Vector2(260, 640))
	var cw := world()
	for i in int(0.5 / dt):
		b.set_target(Vector2(260, 640))
		b.step(dt, cw)
	var t := 0.0
	var t90 := -1.0
	var over := 0.0
	while t < 1.0:
		b.set_target(Vector2(460, 640))
		b.step(dt, cw)
		t += dt
		var x: float = b.center.x
		if t90 < 0.0 and x >= 440.0:
			t90 = t
		over = maxf(over, x - 460.0)
	var err: float = absf(b.center.x - 460.0)
	b.free()
	return Vector3(t90 if t90 >= 0.0 else 9.0, over, err)


func _test_response() -> void:
	var r := _step_response(1.0 / 60.0)
	check(r.x <= 0.12, "follow_200px_fast", "90%% in %.3f s" % r.x)
	check(r.y < 18.0, "follow_small_overshoot", "overshoot %.1f px" % r.y)
	check(r.z < 3.0, "follow_settles", "final error %.1f px" % r.z)


func _test_variable_dt() -> void:
	var ref := _step_response(1.0 / 60.0)
	for hz in [30, 60, 90, 120]:
		var dt := 1.0 / float(hz)
		var r := _step_response(dt)
		check(absf(r.x - ref.x) <= 0.035 and r.y < 22.0 and r.z < 3.0, "dt_consistent_%dhz" % hz,
			"90%% in %.3f s, overshoot %.1f px, err %.1f px" % [r.x, r.y, r.z])
		# stability: zig-zag driving at this dt stays finite and roughly round
		var b := make_blob(Vector2(360, 640))
		var cw := world()
		var worst := 0.0
		var t := 0.0
		while t < 3.0:
			b.set_target(Vector2(360 + sin(t * 9.0) * 220.0, 640 + cos(t * 6.0) * 260.0))
			b.step(dt, cw)
			t += dt
			worst = maxf(worst, max_spread(b) / b.radius)
		check(finite_ok(b) and worst < 2.2, "dt_stable_%dhz" % hz, "max spread %.2f R" % worst)
		b.free()
	# huge frame hitch is clamped (no explosion)
	var b2 := make_blob(Vector2(360, 640))
	var cw2 := world()
	b2.set_target(Vector2(600, 300))
	b2.step(0.5, cw2)
	b2.step(0.25, cw2)
	check(finite_ok(b2) and max_spread(b2) / b2.radius < 2.2, "dt_hitch_clamped", "spread %.2f R" % (max_spread(b2) / b2.radius))
	b2.free()


func _test_dash() -> void:
	var b := make_blob(Vector2(360, 900))
	var cw := world()
	var ended := [0]
	b.dash_ended.connect(func(_p): ended[0] += 1)
	for i in 20:
		b.set_target(Vector2(360, 900))
		b.step(1.0 / 60.0, cw)
	b.dash(Vector2.UP)
	check(b.is_dashing(), "dash_is_dashing")
	var y0: float = b.center.y
	var vmax := 0.0
	var t := 0.0
	while t < Tuning.DASH_TIME * 0.9:
		b.set_target(Vector2(360, 900))   # stale finger target must not yank it back mid-dash
		b.step(1.0 / 60.0, cw)
		t += 1.0 / 60.0
		vmax = maxf(vmax, -b.velocity.y)
	check(vmax > Tuning.DASH_SPEED * 0.85, "dash_speed", "peak %.0f px/s (DASH_SPEED %.0f)" % [vmax, Tuning.DASH_SPEED])
	for i in 30:
		b.set_target(Vector2(360, 900))
		b.step(1.0 / 60.0, cw)
	var travel: float = y0 - b.center.y
	check(not b.is_dashing() and ended[0] == 1, "dash_ends_once", "signals %d" % ended[0])
	check(travel > Tuning.DASH_SPEED * Tuning.DASH_TIME * 0.6, "dash_displacement_kept",
		"travel %.0f px (no yank-back to the stale target)" % travel)
	# the caller re-bases its target on the blob: it follows normally again
	var c: Vector2 = b.center
	for i in 40:
		b.set_target(c + Vector2(100, 0))
		b.step(1.0 / 60.0, cw)
	check(b.center.distance_to(c + Vector2(100, 0)) < 12.0, "dash_follow_after_rebase", "err %.1f px" % b.center.distance_to(c + Vector2(100, 0)))
	check(finite_ok(b) and max_spread(b) / b.radius < 2.2, "dash_stable")
	b.free()


func _test_charge() -> void:
	var b := make_blob(Vector2(360, 640))
	var cw := world()
	for i in 20:
		b.set_target(Vector2(360, 640))
		b.step(1.0 / 60.0, cw)
	var h0: float = b.get_height()
	b.set_charge(1.0)
	var s1 := 0.0
	for i in 4:
		b.set_target(Vector2(360, 640))
		b.step(1.0 / 60.0, cw)
	s1 = b._charge_s
	for i in 50:
		b.set_target(Vector2(360, 640))
		b.step(1.0 / 60.0, cw)
	check(s1 > 0.05 and s1 < 0.9 and b._charge_s > 0.9, "charge_builds_smoothly", "after 4f %.2f, after 54f %.2f" % [s1, b._charge_s])
	check(b.get_height() < h0 * 0.95, "charge_compresses", "height %.1f -> %.1f" % [h0, b.get_height()])
	b.set_charge(0.0)
	for i in 60:
		b.set_target(Vector2(360, 640))
		b.step(1.0 / 60.0, cw)
	check(b._charge_s < 0.05 and absf(b.get_height() - h0) < h0 * 0.05, "charge_releases", "height %.1f" % b.get_height())
	b.free()


func _test_fever() -> void:
	var b := make_blob(Vector2(360, 640))
	var cw := world()
	for i in 30:
		b.set_target(Vector2(360, 640))
		b.step(1.0 / 60.0, cw)
	var a0: float = b.get_area()
	b.set_fever(true)
	for i in 90:
		b.set_target(Vector2(360, 640))
		b.step(1.0 / 60.0, cw)
	check(b._fever_s > 0.9, "fever_on", "fever_s %.2f" % b._fever_s)
	check(b.get_area() > a0 * 1.06, "fever_bigger", "area x%.3f" % (b.get_area() / a0))
	b.set_fever(false)
	for i in 90:
		b.set_target(Vector2(360, 640))
		b.step(1.0 / 60.0, cw)
	check(b._fever_s < 0.1 and absf(b.get_area() / a0 - 1.0) < 0.04, "fever_off", "area x%.3f" % (b.get_area() / a0))
	b.free()


## Steps the blob and ticks its face like a frame would (face eases in _process).
func _frames(b: Node2D, cw: CollisionWorld, n: int, tgt = null) -> void:
	for i in n:
		if tgt != null:
			b.set_target(tgt)
		b.step(1.0 / 60.0, cw)
		b._process(1.0 / 60.0)


func _test_react() -> void:
	var b := make_blob(Vector2(360, 640))
	root.add_child(b)
	var cw := world()
	var tg := Vector2(360, 640)
	_frames(b, cw, 30, tg)
	var face = b.get_node("Face")
	var sc0: float = face._p[face.P_SCALE]
	b.react("near_miss")
	_frames(b, cw, 1, tg)
	var sc1: float = face._p[face.P_SCALE]
	_frames(b, cw, 9, tg)
	var sc2: float = face._p[face.P_SCALE]
	check(sc2 > sc0 * 1.1, "react_near_miss_eyes_pop", "eye scale %.2f -> %.2f" % [sc0, sc2])
	check(sc1 < sc2, "react_blends_not_snaps", "1 frame %.2f, 10 frames %.2f" % [sc1, sc2])
	check(face._p[face.X_SWEAT] > 0.3, "react_near_miss_sweat", "sweat %.2f" % face._p[face.X_SWEAT])
	_frames(b, cw, 90, tg)
	check(b._react == "" and absf(face._p[face.P_SCALE] - sc0) < 0.05, "react_expires", "eye scale %.2f" % face._p[face.P_SCALE])
	var ok := true
	for k in Blob.REACTIONS:
		b.react(k)
		check(b._react == k, "react_" + k)
		_frames(b, cw, 20, tg)
		ok = ok and finite_ok(b)
	b.react("not_a_reaction")
	check(b._react == "" or Blob.REACTIONS.has(b._react), "react_unknown_ignored")
	_frames(b, cw, 120, tg)
	check(ok and finite_ok(b) and max_spread(b) / b.radius < 1.6, "react_all_stable", "spread %.2f R" % (max_spread(b) / b.radius))
	# celebrate hops (visual offset) and lands again
	b.react("celebrate")
	var hop := 0.0
	for i in 80:
		_frames(b, cw, 1, tg)
		hop = maxf(hop, -b._hop_off)
	check(hop > b.radius * 0.2 and absf(b._hop_off) < 1.0, "react_celebrate_hop", "peak %.1f px" % hop)
	b.free()


func _test_danger() -> void:
	var b := make_blob(Vector2(360, 640))
	root.add_child(b)
	var cw := world()
	var tg := Vector2(360, 640)
	_frames(b, cw, 20, tg)
	var face = b.get_node("Face")
	var sc0: float = face._p[face.P_SCALE]
	b.set_danger(1.0)
	_frames(b, cw, 3, tg)
	var mid: float = b._danger_s
	_frames(b, cw, 60, tg)
	check(mid > 0.02 and mid < 0.7 and b._danger_s > 0.9, "danger_gradual", "3f %.2f, 63f %.2f" % [mid, b._danger_s])
	check(face._p[face.P_SCALE] > sc0 * 1.05 and face._p[face.P_SLOPE] < -0.1, "danger_eyes_widen_brows_worry",
		"scale %.2f -> %.2f, slope %.2f" % [sc0, face._p[face.P_SCALE], face._p[face.P_SLOPE]])
	b.set_danger(NAN)
	_frames(b, cw, 90, tg)
	check(b._danger_s < 0.1, "danger_nan_safe")
	b.free()


func _test_idle() -> void:
	var b := make_blob(Vector2(360, 640))
	root.add_child(b)
	var cw := world()
	b._rng.seed = 7      # deterministic idle choices
	_frames(b, cw, 20, Vector2(360, 640))
	b.release()
	var acts := {}
	var t := 0.0
	var first := -1.0
	while t < 16.0:
		_frames(b, cw, 1)
		t += 1.0 / 60.0
		if b._idle_act != "":
			acts[b._idle_act] = true
			if first < 0.0:
				first = t
	check(first > 2.0 and first < 6.0, "idle_starts_after_2s", "first act at %.2f s" % first)
	check(acts.size() >= 2, "idle_varied", str(acts.keys()))
	check(finite_ok(b) and max_spread(b) / b.radius < 1.7, "idle_stable", "spread %.2f R" % (max_spread(b) / b.radius))
	b.set_target(b.center)
	_frames(b, cw, 2, b.center)
	check(b._idle_act == "" and b._undriven == 0.0, "idle_stops_when_driven")
	b.idle_life = false
	b.release()
	acts.clear()
	t = 0.0
	while t < 8.0:
		_frames(b, cw, 1)
		t += 1.0 / 60.0
		if b._idle_act != "":
			acts[b._idle_act] = true
	check(acts.is_empty(), "idle_life_off")
	b.free()


# ---------------------------------------------------------------- rendered micro-benchmark
# timeout 200 xvfb-run -a -s "-screen 0 720x1280x24" godot --path . --rendering-driver opengl3 --resolution 720x1280 --fixed-fps 60 -s res://tests/test_blob.gd

const TrailScript := preload("res://scripts/blob/blob_trail.gd")


func _bench_render() -> void:
	var bg := ColorRect.new()
	bg.color = Color("fde6f1")
	bg.size = Vector2(720, 1280)
	root.add_child(bg)
	var base := await _measure_frames(60, [], null)
	print("BENCH base (background only): drawcalls=%.1f" % base.x)
	for q in [2, 0]:
		Tuning.quality = q
		for style in ["goo", "sparkle"]:
			for eyes in ["classic", "sparkle"]:
				for split in [false, true]:
					var trail: Node2D = TrailScript.new()
					root.add_child(trail)
					var blobs: Array = []
					var nb := 2 if split else 1
					for k in nb:
						var b: Node2D = BlobScript.new()
						root.add_child(b)
						var r := Tuning.BLOB_RADIUS * (Tuning.SPLIT_RADIUS_FACTOR if split else 1.0)
						b.init_blob(Vector2(360 + (k * 2 - 1) * 160 * int(split), 800), r, "x", eyes)
						b.set_skin_data({"base": Color("ff7eb6"), "secondary": Color("ffd1e6"), "pattern": "gradient", "gloss": 0.85, "translucency": 0.3, "glow": 0.6})
						blobs.append(b)
					trail.setup(style, Color("ff7eb6"))
					trail.drift = Vector2(0, 300)
					var r2 := await _measure_frames(150, blobs, trail)
					print("BENCH q=%d trail=%-8s eyes=%-8s %s: blob+trail drawcalls=%.1f  process=%.3fms  frame(wall)=%.2fms" % [q, style, eyes, "split " if split else "single", r2.x - base.x, r2.y, r2.z])
					for b in blobs:
						b.queue_free()
					trail.queue_free()
					await process_frame
	Tuning.quality = 2


## Returns (avg draw calls, avg process ms, avg wall ms) over the last 2/3 of n frames.
func _measure_frames(n: int, blobs: Array, trail: Node2D) -> Vector3:
	var cw := CollisionWorld.new()
	cw.bounds = Rect2(0, 0, 720, 1280)
	var dc := 0.0
	var pr := 0.0
	var wall := 0.0
	var cnt := 0
	var t := 0.0
	var last := Time.get_ticks_usec()
	for f in n:
		t += 1.0 / 60.0
		for k in blobs.size():
			var b: Node2D = blobs[k]
			var home := Vector2(360 + (k * 2 - 1) * 160 * int(blobs.size() > 1), 800)
			b.set_target(home + Vector2(sin(t * 2.6) * 120.0, cos(t * 1.9) * 160.0))
			b.step(1.0 / 60.0, cw)
			trail.feed(b.center, b.radius, b.velocity, 1.0 / 60.0, k)
		await process_frame
		var now := Time.get_ticks_usec()
		if f >= n / 3:
			dc += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
			pr += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
			wall += (now - last) / 1000.0
			cnt += 1
		last = now
	return Vector3(dc / cnt, pr / cnt, wall / cnt)


# ---------------------------------------------------------------- v1.2 power-up hooks

func _mean_spread(b: Node2D) -> float:
	var m := 0.0
	for p in b.points:
		m += p.distance_to(b.center)
	return m / float(b.points.size())


func _test_size_mult() -> void:
	var b := make_blob(Vector2(360, 640))
	var cw := world()
	for i in 30:
		b.step(1.0 / 60.0, cw)
	var r0: float = b.radius
	var s0 := _mean_spread(b)
	b.set_size_mult(1.6)
	var peak := 0.0
	var ok := true
	for i in 72:
		b.step(1.0 / 60.0, cw)
		peak = maxf(peak, b.radius)
		ok = ok and finite_ok(b)
	check(ok and absf(b.radius - r0 * 1.6) < r0 * 0.02, "size_mult_radius_settles", "r %.1f -> %.1f (peak %.1f)" % [r0, b.radius, peak])
	check(peak > r0 * 1.6 and peak < r0 * 1.8, "size_mult_springy_overshoot", "peak x%.2f" % (peak / r0))
	var s1 := _mean_spread(b)
	check(absf(s1 / s0 - 1.6) < 0.12, "size_mult_body_matches_radius", "outline spread %.1f -> %.1f (x%.2f)" % [s0, s1, s1 / s0])
	check(absf(b.get_area() / b.get_rest_area() - 1.0) < 0.25, "size_mult_area_consistent", "area/rest %.2f" % (b.get_area() / b.get_rest_area()))
	# survives re-init (split / merge / respawn re-init the blob with the base radius)
	b.init_blob(Vector2(360, 640), r0, "classic", "classic")
	check(absf(b.radius - r0 * 1.6) < r0 * 0.03, "size_mult_survives_init_blob", "r %.1f" % b.radius)
	b.set_size_mult(1.0)
	for i in 90:
		b.step(1.0 / 60.0, cw)
	check(absf(b.radius - r0) < 0.3 and absf(_mean_spread(b) - s0) < s0 * 0.08, "size_mult_back_to_normal", "r %.2f spread %.1f" % [b.radius, _mean_spread(b)])
	# rapid toggling never explodes
	for i in 60:
		b.set_size_mult(1.6 if i % 6 < 3 else 1.42, false)
		b.step(1.0 / 60.0, cw)
	check(finite_ok(b) and max_spread(b) < r0 * 2.6, "size_mult_toggle_stable", "max spread %.1f" % max_spread(b))
	b.free()


func _run_wall(ghost: bool) -> Node2D:
	var b := make_blob(Vector2(360, 700))
	b.set_ghost(ghost)
	var cw := world()
	for i in 150:
		cw.clear()
		cw.add_solid(Geo.rect(Vector2(360, 420), Vector2(720, 200)))
		b.set_target(Vector2(360, 220))
		b.step(1.0 / 60.0, cw)
	return b


func _test_ghost() -> void:
	var solid := _run_wall(false)
	check(solid.center.y > 520.0, "ghost_off_blocked_by_wall", "centre y %.1f" % solid.center.y)
	solid.free()
	var g := _run_wall(true)
	check(g.center.y < 320.0 and finite_ok(g), "ghost_passes_through_wall", "centre y %.1f" % g.center.y)
	check(g.is_ghost(), "ghost_flag")
	# overlap query used before ghost mode ends
	var cw := world()
	cw.add_solid(Geo.rect(Vector2(360, 300), Vector2(720, 200)))
	var inside := make_blob(Vector2(360, 300))
	inside.set_ghost(true)
	inside.step(1.0 / 60.0, cw)
	check(inside.solid_overlap(cw) > 0.9 and g.solid_overlap(world()) == 0.0, "ghost_solid_overlap_query", "%.2f" % inside.solid_overlap(cw))
	inside.free()
	# ghost never leaves the playfield (bounds still apply)
	var top := 1280.0 * Tuning.TOP_MARGIN_FRAC
	var ok := true
	var cw2 := world()
	for i in 240:
		var tgt := Vector2(-900.0, -600.0) if i < 120 else Vector2(1800.0, 900.0)
		cw2.clear()
		cw2.add_solid(Geo.rect(Vector2(360, 640), Vector2(720, 300)))
		g.set_target(tgt)
		g.step(1.0 / 60.0, cw2)
		for p in g.points:
			if p.x < -0.5 or p.x > 720.5 or p.y < top - 0.5:
				ok = false
	check(ok and finite_ok(g), "ghost_stays_inside_bounds", "centre %s" % str(g.center))
	g.set_ghost(false)
	check(not g.is_ghost(), "ghost_off_again")
	g.free()
