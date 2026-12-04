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
	_test_stability()
	_test_recovery()
	_test_squeeze_width()
	_test_slot()
	_test_crush()
	_test_bouncer_and_impact()
	_test_death()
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
	print("INFO step cost: %.3f ms per step (3 substeps, %d points, 7 solids nearby)" % [us / 1000.0, b.point_count])
	check(us < 2500.0, "step_cost", "%.3f ms" % (us / 1000.0))
	b.free()
