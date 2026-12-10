extends SceneTree
## Adventure mode tests (owner: adventure agent).
## Run: godot --headless --path . --fixed-fps 60 -s res://tests/test_adventure.gd [-- quick | bosses]
##   1. data: 6 worlds x 10 levels, every pattern id exists, objectives well-formed, challenge kinds present
##   2. every level's course (generator, forced scroll at the level's speed) reaches its finish line / boss without
##      errors; every screen row keeps a free gap >= MIN_GAP (SQUEEZE_GAP in squeeze bands), boss attacks included;
##      checkpoint lines on levels >= 5; objective targets achievable (<= 75% of what the course offers);
##      prints droplet counts for calibrating AdventureData.DROPLET_TARGETS
##   3. boss: 3 phases by HP, weak point smash only while open, power cores, defeat -> done
##   4. stars / unlocks / rewards / save-load round trip
##   5. game integration: finish line -> results (stars, rewards), checkpoint respawn once, boss level clear

var AD: GDScript
var SaveN: Node
var fails := 0
var quick := false
const DT := 1.0 / 60.0
const ROW_STEP := 8.0
var rows: Array = []
var row_sq: PackedInt32Array = PackedInt32Array()
var worst_free := INF
var _row_fails := 0


func check(cond: bool, msg: String) -> void:
	if not cond:
		print("FAIL ", msg)
		fails += 1


func pass_(msg: String) -> void:
	print("PASS ", msg)


func _initialize() -> void:
	await process_frame
	SaveN = root.get_node("Save")
	SaveN.persist = false
	AD = load("res://scripts/adventure/adventure_data.gd")
	quick = OS.get_cmdline_user_args().has("quick")
	var t0 := Time.get_ticks_msec()
	_test_data()
	_test_courses()
	_test_boss_unit()
	_test_progress()
	_test_save_roundtrip()
	await _test_game_finish()
	await _test_game_checkpoint()
	await _test_game_boss()
	AD.reset_progress()
	print("test_adventure: %d ms" % (Time.get_ticks_msec() - t0))
	if fails == 0:
		print("PASS test_adventure")
	else:
		print("FAIL test_adventure: %d failures" % fails)
	quit(0 if fails == 0 else 1)


# ============================================================================================ 1. data

func _test_data() -> void:
	var f0 := fails
	var lib: Array = load("res://scripts/world/patterns.gd").new().library()
	var by_id := {}
	for p in lib:
		by_id[p.id] = p
	var ids: Array = AD.all_level_ids()
	check(ids.size() == 60, "60 levels (got %d)" % ids.size())
	var seeds := {}
	for id in ids:
		var lv: Dictionary = AD.level(id)
		for k in ["id", "world", "index", "name", "theme", "variant", "weather", "seed", "diff", "intro", "pool", "outro",
				"events", "objectives", "reward", "finish", "checkpoint", "boss"]:
			check(lv.has(k), "%s has %s" % [id, k])
		check(ThemeStyles.IDS.has(str(lv.theme)), "%s theme %s exists" % [id, lv.theme])
		check(int(lv.variant) >= 0 and int(lv.variant) <= 3, "%s variant 0..3" % id)
		check(AD.WEATHER_IDS.has(str(lv.weather)), "%s weather '%s' known" % [id, lv.weather])
		check(not seeds.has(int(lv.seed)), "%s unique seed" % id)
		seeds[int(lv.seed)] = true
		var boss := bool(lv.boss)
		check(boss == (int(lv.index) == 10), "%s boss on level 10 only" % id)
		var all_ids: Array = (lv.intro as Array) + (lv.outro as Array) + (lv.pool as Dictionary).keys()
		for pid in all_ids:
			check(by_id.has(pid), "%s pattern '%s' exists" % [id, pid])
			if by_id.has(pid):
				check(not bool(by_id[pid].get("event_only", false)), "%s pattern '%s' is not event-only" % [id, pid])
		if not boss:
			check((lv.pool as Dictionary).size() >= 4, "%s pool has >= 4 patterns" % id)
			check(float(lv.finish) > 4000.0, "%s finish distance" % id)
			for e in lv.events:
				check(["droplet_rain", "rush", "chaser"].has(str(e[1])) and float(e[0]) > 0.1 and float(e[0]) < 0.9,
					"%s event %s well-formed" % [id, str(e)])
		else:
			check(str(lv.get("boss_id", "")) == "w%d" % int(lv.world), "%s boss id" % id)
			check(float(lv.get("arena_at", 0.0)) > 1500.0, "%s arena distance" % id)
		var d: Array = lv.diff
		check(float(d[0]) <= float(d[1]) and float(d[1]) <= float(Tuning.MAX_LEVEL), "%s diff range" % id)
		var objs: Array = lv.objectives
		check(objs.size() == 3 and str(objs[0].type) == "finish" and str(objs[1].type) == "droplets", "%s objective layout" % id)
		var ct := str(objs[2].type)
		check(AD.CHALLENGE_TEXT.has(ct), "%s challenge type %s known" % [id, ct])
		check(int(objs[2].target) >= 0 and int(objs[1].target) > 0, "%s objective targets" % id)
		check(str(objs[2].text).find("%") < 0, "%s objective text formatted" % id)
		if AD.CHALLENGE_KINDS.has(ct):
			var need: Array = AD.CHALLENGE_KINDS[ct]
			var found := false
			for pid in all_ids:
				if by_id.has(pid):
					for k in by_id[pid].kinds:
						if need.has(k):
							found = true
			check(found, "%s challenge %s has its obstacle kind in the course" % [id, ct])
		check(int(lv.reward.get("coins", 0)) > 0, "%s reward coins" % id)
	# difficulty ramps up across the 9 course levels of each world
	for w in range(1, 7):
		var prev := -1.0
		for i in range(1, 10):
			var dd: Array = AD.level(AD.level_id(w, i)).diff
			check(float(dd[1]) >= prev, "w%d level %d difficulty does not drop" % [w, i])
			prev = float(dd[1])
	if fails == f0:
		pass_("data: 60 levels, patterns, objectives, challenge kinds")


# ============================================================================================ 2. courses

func _test_courses() -> void:
	var f0 := fails
	var calib := []
	var ids: Array = AD.all_level_ids()
	if quick:
		ids = ["w1_1", "w1_5", "w2_10", "w4_7", "w6_9", "w6_10"]
	if OS.get_cmdline_user_args().has("bosses"):
		ids = ["w1_10", "w2_10", "w3_10", "w4_10", "w5_10", "w6_10"]
	for id in ids:
		var r := _run_course(id)
		calib.append(r)
	var line := ""
	for r in calib:
		line += "%s:%d/%d " % [r.id, int(r.target), int(r.drops)]
	print("DROPLETS (target/spawned) ", line)
	var sugg := ""
	for w in range(1, 7):
		var arr := []
		for r in calib:
			if int(AD.world_of(r.id)) == w:
				arr.append(int(round(float(r.drops) * 0.5 / 5.0)) * 5)
		sugg += str(arr) + " "
	print("DROPLET_TARGETS suggestion (50%%): %s" % sugg)
	print("course min free gap: %.0f px" % worst_free)
	if fails == f0:
		pass_("courses: %d levels reach finish / beat boss, rows fair, checkpoints, objectives achievable" % ids.size())


func _run_course(id: String) -> Dictionary:
	var lv: Dictionary = AD.level(id)
	var gen := LevelGenerator.new()
	root.add_child(gen)
	gen.setup(int(lv.seed), str(lv.theme), "none")
	gen.set_course(AD.course_spec(id))
	var order: Array[String] = []
	gen.pattern_started.connect(func(pid: String, _f: bool, _h: String) -> void: order.append(pid))
	var view := Rect2(0, 0, 720, 1280)
	var cw := CollisionWorld.new()
	var nrows := int(view.size.y / ROW_STEP) + 1
	if rows.size() != nrows:
		rows.resize(nrows)
		for i in nrows:
			rows[i] = []
		row_sq.resize(nrows)
	var scroll := 0.0
	var t := 0.0
	var drops := 0
	var rares := 0
	var kinds := {}
	var seen := {}
	var done := false
	var boss_phases := {}
	var cp_ok := false
	var d0: float = lv.diff[0]
	var d1: float = lv.diff[1]
	var ref: float = view.size.y * AD.SCROLL_REF_Y
	var limit := 600.0
	_row_fails = 0
	while t < limit:
		var prog := 0.0
		if gen.finish_local < INF:
			prog = clampf(scroll / maxf(1.0, ref - gen.finish_local), 0.0, 1.0)
		elif bool(lv.boss):
			prog = clampf(scroll / maxf(1.0, ref - gen.arena_local), 0.0, 1.0)
		var d := lerpf(d0, d1, prog)
		var sp: float = AD.speed_at(d)
		if gen.boss_spawned:
			sp *= 0.42
		scroll += sp * DT
		gen.position.y = scroll
		var c0: int = gen.droplets.active_count()
		var r0: int = gen.droplets.count_kind("rare")
		gen.update_world(DT, scroll, sp, d, view, t < Tuning.GRACE_SECONDS)
		drops += gen.droplets.active_count() - c0
		rares += maxi(0, gen.droplets.count_kind("rare") - r0)
		gen.droplets.update_field(DT, [], view)
		for o in gen.get_obstacles():
			var key := "%d:%d" % [o.get_instance_id(), int(o.position.y)]
			if not seen.has(key) and o.kind != "boss":
				seen[key] = true
				kinds[o.kind] = int(kinds.get(o.kind, 0)) + 1
		cw.clear()
		gen.register_collisions(cw, view)
		_check_rows(cw, view, id, t)
		t += DT
		var b: Node2D = gen.get_boss()
		if b != null:
			boss_phases[int(b.phase)] = true
			if not b.cores.is_empty():
				b.debug_collect_all()
		if gen.checkpoint_node != null:
			cp_ok = true
		if gen.finish_node != null and str(gen.finish_node.mode) == "finish" and gen.finish_local + scroll >= ref:
			done = true
			break
		if bool(lv.boss) and gen.boss_spawned and gen.get_boss() == null:
			done = true
			break
		if _row_fails > 200:
			break
	check(done, "%s: course completes (t=%.0f s, scroll %.0f)" % [id, t, scroll])
	if not bool(lv.boss):
		check(t > 35.0 and t < 200.0, "%s: duration %.0f s in range" % [id, t])
		check(cp_ok == bool(lv.checkpoint), "%s: checkpoint line present == %s" % [id, str(lv.checkpoint)])
		# intro patterns come first, in order
		var intro: Array = lv.intro
		for i in intro.size():
			check(i < order.size() and order[i] == intro[i], "%s: intro[%d] %s first (got %s)" % [id, i, intro[i], str(order.slice(0, 4))])
		for i in order.size():
			for j in range(maxi(0, i - 2), i):
				if order[j] == order[i] and not (lv.intro as Array).has(order[i]) and not (lv.outro as Array).has(order[i]):
					check(false, "%s: %s repeats within 3" % [id, order[i]])
	else:
		check(boss_phases.has(1) and boss_phases.has(2) and boss_phases.has(3), "%s: boss went through 3 phases %s" % [id, str(boss_phases.keys())])
	# objectives achievable
	var objs: Array = lv.objectives
	var target := int(objs[1].target)
	check(float(target) <= 0.75 * float(drops), "%s: droplet target %d <= 75%% of %d spawned" % [id, target, drops])
	var ct := str(objs[2].type)
	var ctg := int(objs[2].target)
	match ct:
		"smash":
			check(float(ctg) <= 0.7 * float(kinds.get("jelly_wall", 0)), "%s: smash %d vs %d jelly walls" % [id, ctg, int(kinds.get("jelly_wall", 0))])
		"perfect":
			var n := int(kinds.get("squeeze_gate", 0)) + int(kinds.get("tunnel", 0))
			check(float(ctg) <= 0.6 * float(n), "%s: perfect %d vs %d gates" % [id, ctg, n])
		"squeeze":
			var n2 := int(kinds.get("squeeze_gate", 0)) + int(kinds.get("tunnel", 0)) + int(kinds.get("pulse_gap", 0))
			check(float(ctg) <= 0.7 * float(n2), "%s: squeeze %d vs %d gaps" % [id, ctg, n2])
		"rare":
			check(float(ctg) <= 0.7 * float(rares), "%s: rare %d vs %d rares" % [id, ctg, rares])
		"combo":
			check(float(ctg) <= 0.5 * float(drops), "%s: combo %d vs %d droplets" % [id, ctg, drops])
		"time":
			check(ctg >= 45, "%s: boss time target %d plausible" % [id, ctg])
	root.remove_child(gen)
	gen.free()
	return {"id": id, "drops": drops, "target": target}


func _check_rows(cw: CollisionWorld, view: Rect2, ctx: String, time: float) -> void:
	var nrows := rows.size()
	for i in nrows:
		(rows[i] as Array).clear()
		row_sq[i] = 0
	var top := view.size.y * Tuning.TOP_MARGIN_FRAC
	for lst in [cw.solids, cw.hazards]:
		for e in lst:
			var s: Dictionary = e.shape
			var r: Rect2 = e.rect
			if e.obstacle != null and e.obstacle.kind == "chaser":
				continue
			var i0 := maxi(0, int(ceil((r.position.y - view.position.y) / ROW_STEP)))
			var i1 := mini(nrows - 1, int(floor((r.end.y - view.position.y) / ROW_STEP)))
			var sq := 1 if (e.obstacle != null and e.obstacle.band_hint == "squeeze") else 0
			for i in range(i0, i1 + 1):
				var y := view.position.y + float(i) * ROW_STEP
				if y < top:
					continue
				var iv := _slice(s, y)
				if iv.x <= iv.y:
					(rows[i] as Array).append(iv)
					if sq:
						row_sq[i] = 1
	for i in nrows:
		var lst2: Array = rows[i]
		if lst2.is_empty():
			continue
		lst2.sort()
		var free := 0.0
		var cur := 0.0
		for iv in lst2:
			var v: Vector2 = iv
			if v.x > cur:
				free = maxf(free, minf(v.x, 720.0) - cur)
			cur = maxf(cur, v.y)
		free = maxf(free, 720.0 - cur)
		worst_free = minf(worst_free, free)
		var need := Tuning.SQUEEZE_GAP if row_sq[i] == 1 else Tuning.MIN_GAP
		if free < need:
			_row_fails += 1
			if _row_fails > 6:
				fails += 1
				continue
			check(false, "%s t=%.1f row y=%.0f free=%.1f < %.0f (%s)" % [ctx, time, view.position.y + float(i) * ROW_STEP, free, need,
				_who(cw, view.position.y + float(i) * ROW_STEP)])


func _who(cw: CollisionWorld, y: float) -> String:
	var out := ""
	for lst in [cw.solids, cw.hazards]:
		for e in lst:
			var r: Rect2 = e.rect
			if y >= r.position.y and y <= r.end.y and e.obstacle != null:
				var extra := ""
				if e.obstacle.kind == "boss":
					extra = ":" + e.obstacle.current_attack()
				out += "%s/%s%s[%.0f..%.0f] " % [e.obstacle.band_id, e.obstacle.kind, extra, r.position.x, r.end.x]
	return out


func _slice(s: Dictionary, y: float) -> Vector2:
	match s.type:
		"circle":
			var c: Vector2 = s.c
			var r: float = s.r
			var dy := y - c.y
			if absf(dy) >= r:
				return Vector2(1, 0)
			var h := sqrt(r * r - dy * dy)
			return Vector2(c.x - h, c.x + h)
		"capsule":
			var a: Vector2 = s.a
			var b: Vector2 = s.b
			var r2: float = s.r
			var res := Vector2(INF, -INF)
			for c2 in [a, b]:
				var dy2: float = y - (c2 as Vector2).y
				if absf(dy2) < r2:
					var h2 := sqrt(r2 * r2 - dy2 * dy2)
					res.x = minf(res.x, (c2 as Vector2).x - h2)
					res.y = maxf(res.y, (c2 as Vector2).x + h2)
			var d := b - a
			if d.length_squared() > 0.0001:
				var nrm := d.normalized().orthogonal() * r2
				var pr := _poly_slice(PackedVector2Array([a + nrm, b + nrm, b - nrm, a - nrm]), y)
				if pr.x <= pr.y:
					res.x = minf(res.x, pr.x)
					res.y = maxf(res.y, pr.y)
			return res if res.x <= res.y else Vector2(1, 0)
		"poly":
			return _poly_slice(s.pts, y)
	return Vector2(1, 0)


func _poly_slice(pts: PackedVector2Array, y: float) -> Vector2:
	var n := pts.size()
	var lo := INF
	var hi := -INF
	for i in n:
		var p := pts[i]
		var q := pts[(i + 1) % n]
		if (p.y <= y and q.y >= y) or (q.y <= y and p.y >= y):
			if absf(q.y - p.y) < 0.0001:
				lo = minf(lo, minf(p.x, q.x))
				hi = maxf(hi, maxf(p.x, q.x))
				continue
			var x := p.x + (q.x - p.x) * (y - p.y) / (q.y - p.y)
			lo = minf(lo, x)
			hi = maxf(hi, x)
	return Vector2(lo, hi) if lo <= hi else Vector2(1, 0)


# ============================================================================================ 3. boss unit

func _test_boss_unit() -> void:
	var f0 := fails
	var holder := Node2D.new()
	root.add_child(holder)
	for w in range(1, 7):
		var b: Node2D = load("res://scripts/world/obstacles/boss.gd").new()
		b.prepare("boss", 77 + w, "boss", "")
		b.setup({"world": "w%d" % w, "hp": 12}, ThemeStyles.get_style(str(AD.world(w).theme)), 10.0)
		holder.add_child(b)
		b.anchor(0.0, 1280.0)
		var phases := [1]
		var attacks := {}
		b.phase_changed.connect(func(ph: int) -> void: phases.append(ph))
		b.attack_started.connect(func(a: String) -> void: attacks[a] = true)
		var defeated := [false]
		b.defeated.connect(func(_p: Vector2) -> void: defeated[0] = true)
		check(b.state == "enter" and not b.is_vulnerable(), "w%d boss enters invulnerable" % w)
		check(not b.hit(1), "w%d no damage during the intro" % w)
		var cw := CollisionWorld.new()
		var smashed := false
		var closed_smash_ok := true
		var t := 0.0
		while t < 240.0 and not b.is_done():
			b.tick(DT)
			cw.clear()
			b.register(cw)
			t += DT
			if b.is_vulnerable() and not b.weak_open and b.smash(b.weak_point()):
				closed_smash_ok = false
			if b.weak_open and not smashed and b.state == "open":
				var hp0: int = b.hp
				smashed = b.smash(b.weak_point())
				check(smashed and b.hp == hp0 - 2 and not b.weak_open, "w%d weak point smash = 2 damage and closes" % w)
			elif not b.cores.is_empty():
				var ok := true
				for c in b.cores:
					if float(c.t) < 0.5:
						ok = false
				if ok:
					b.debug_collect_all()
		check(closed_smash_ok, "w%d closed weak point ignores smashes" % w)
		check(b.is_done() and defeated[0], "w%d boss defeated and done (t=%.0f hp=%d state=%s)" % [w, t, b.hp, b.state])
		check(phases == [1, 2, 3], "w%d phases 1 -> 2 -> 3 (%s)" % [w, str(phases)])
		check(attacks.size() >= 3, "w%d boss used %d attack types %s" % [w, attacks.size(), str(attacks.keys())])
		check(t > 30.0, "w%d fight lasted %.0f s (not trivial)" % [w, t])
		b.queue_free()
	holder.queue_free()
	if fails == f0:
		pass_("boss: 6 bosses, 3 phases, cores + weak point, defeat")


# ============================================================================================ 4. progress

func _test_progress() -> void:
	var f0 := fails
	AD.reset_progress()
	check(AD.total_stars() == 0, "fresh progress has 0 stars")
	check(AD.is_level_unlocked("w1_1") and not AD.is_level_unlocked("w1_2"), "only 1-1 open at start")
	check(not AD.is_world_unlocked(2), "world 2 locked at start")
	check(AD.current_level_id() == "w1_1", "current level is 1-1")
	var lv: Dictionary = AD.level("w1_1")
	var tgt := int(lv.objectives[1].target)
	var stats := {"finished": true, "droplets": tgt, "hits": 0, "near_misses": 0, "perfects": 0, "best_combo": 0,
		"smashes": 0, "rares": 0, "squeezes": 0, "time": 0.0}
	check(AD.evaluate("w1_1", stats) == 3, "finish + droplets = stars 1 and 2 (mask 3)")
	stats.best_combo = int(lv.objectives[2].target)
	check(AD.evaluate("w1_1", stats) == 7, "combo challenge = mask 7")
	stats.finished = false
	check(AD.evaluate("w1_1", stats) == 0, "unfinished run earns no stars")
	var coins0: int = SaveN.coins
	var r: Dictionary = AD.record_result("w1_1", 3, 1234)
	check(r.stars == 2 and r.first_clear and r.new_best and int(r.reward.get("coins", 0)) > 0, "first clear: 2 stars + reward %s" % str(r))
	AD.grant(r.reward)
	check(SaveN.coins > coins0, "reward granted (coins %d -> %d)" % [coins0, SaveN.coins])
	check(AD.is_level_unlocked("w1_2"), "1-2 unlocked after clearing 1-1")
	var r2: Dictionary = AD.record_result("w1_1", 5, 900)
	check(r2.new_stars == 1 and r2.best_stars == 3 and not r2.first_clear and not r2.new_best, "replay adds the missing star only: %s" % str(r2))
	check(int(r2.reward.get("coins", 0)) == 25, "new star + 3-star bonus = 25 coins (got %s)" % str(r2.reward))
	check(AD.stars_of("w1_1") == 3 and AD.best_of("w1_1") == 1234, "stars / best stored")
	var r3: Dictionary = AD.record_result("w1_1", 1, 100)
	check(r3.new_stars == 0 and AD.stars_of("w1_1") == 3, "worse run never removes stars")
	# star gate: 18 stars open world 2
	for i in range(2, 7):
		AD.record_result(AD.level_id(1, i), 7, 100)
	check(AD.total_stars() == 18 and AD.is_world_unlocked(2), "18 stars open world 2 (stars %d)" % AD.total_stars())
	check(not AD.is_world_unlocked(3), "world 3 still locked")
	check(AD.is_level_unlocked("w2_1") and not AD.is_level_unlocked("w2_2"), "2-1 open, 2-2 locked")
	# boss clear opens the next world regardless of stars
	AD.reset_progress()
	for i in range(1, 11):
		AD.record_result(AD.level_id(1, i), 1, 100)
	check(AD.total_stars() == 10 and AD.is_world_unlocked(2), "beating King Gummy opens world 2 with only 10 stars")
	var rb: Dictionary = AD.record_result("w1_10", 1, 100)
	check(rb.boss and AD.boss_cleared(1), "boss result flagged")
	check(AD.next_level_id("w1_10") == "w2_1" and AD.next_level_id("w6_10") == "", "next level ids")
	check(AD.short_label("w3_10") == "3-B" and AD.short_label("w2_4") == "2-4", "short labels")
	AD.reset_progress()
	if fails == f0:
		pass_("progress: stars, masks, best, rewards, gates, boss unlock")


func _test_save_roundtrip() -> void:
	var f0 := fails
	var old_path: String = SaveN.save_path
	SaveN.save_path = "user://test_adventure_save.json"
	SaveN.persist = true
	AD.reset_progress()
	AD.record_result("w1_1", 7, 4321)
	AD.record_result("w1_2", 1, 10)
	SaveN.flush()
	SaveN.load_game()
	check(AD.stars_of("w1_1") == 3 and AD.stars_of("w1_2") == 1 and AD.best_of("w1_1") == 4321, "progress survives save/load")
	check(AD.is_cleared("w1_2") and AD.is_level_unlocked("w1_3") and AD.total_stars() == 4, "cleared / unlock survive save/load")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SaveN.save_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SaveN.save_path + ".bak"))
	SaveN.persist = false
	SaveN.save_path = old_path
	AD.reset_progress()
	if fails == f0:
		pass_("save/load round trip")


# ============================================================================================ 5. game

func _new_game(level_id: String) -> Node2D:
	var g: Node2D = load("res://scripts/game/game.gd").new()
	g.setup({"mode": "adventure", "level_id": level_id})
	root.add_child(g)
	for i in 4:
		await physics_frame
	g.input.inject_touch(0, true, Vector2(360, 1000))
	await physics_frame
	await physics_frame
	g.input.inject_touch(0, false, Vector2(360, 1000))
	return g


## Steps the game directly (no rendering) until cond() or timeout (game seconds). Keeps the blob invulnerable
## unless `mortal`, and steers it towards the horizontal centre of the widest free row.
func _step(g: Node2D, secs: float, cond: Callable, mortal: bool = false) -> bool:
	var t := 0.0
	while t < secs:
		if not mortal and g.state == "running":
			g.run.invuln = 100.0
		g._process(DT)
		t += DT
		if cond.call():
			return true
	return false


func _free_game(g: Node2D) -> void:
	g._leave()
	root.remove_child(g)
	g.free()


func _test_game_finish() -> void:
	var f0 := fails
	AD.reset_progress()
	var g := await _new_game("w1_1")
	check(g.mode == "adventure" and g.adventure != null, "game runs in adventure mode with a director")
	check(g.world.is_course(), "generator in scripted course mode")
	check(g.state == "running", "touch starts the level (state %s)" % g.state)
	var ok := _step(g, 200.0, func() -> bool: return g.state == "results")
	check(ok, "w1_1 reaches the finish and shows results (state %s, progress %.2f)" % [g.state, g.adventure.progress()])
	var d: Dictionary = g.end_result.get("_run", {})
	var adv: Dictionary = d.get("adventure", {})
	check(str(d.get("mode", "")) == "adventure" and str(d.get("level_id", "")) == "w1_1", "run dict carries mode + level id")
	check(bool(adv.get("finished", false)) and int(adv.get("stars", 0)) >= 1, "level cleared with >= 1 star (%s)" % str(adv.get("mask", "?")))
	check(AD.is_cleared("w1_1") and AD.is_level_unlocked("w1_2"), "1-1 cleared, 1-2 unlocked")
	check(g.results.shown and g.results.next_btn.visible, "results panel shows the adventure layout with NEXT")
	check(not g.results.play_btn.visible and g.results.retry_btn.visible and g.results.map_btn.visible, "RETRY + MAP buttons")
	check(g.zone_themes.size() >= 0 and int(g.run.events) == 0, "no random run events in adventure")
	_free_game(g)
	if fails == f0:
		pass_("game: 1-1 finish line -> results, stars recorded, next unlocked")


func _test_game_checkpoint() -> void:
	var f0 := fails
	AD.reset_progress()
	var g := await _new_game("w1_5")
	var ok := _step(g, 200.0, func() -> bool: return g.adventure.cp_passed)
	check(ok, "w1_5 passes its checkpoint")
	_step(g, 2.0, func() -> bool: return false)
	var drops_at_cp: int = g.adventure._cp_droplets
	g.run.invuln = 0.0
	g._in_safe = false
	g.run.hp = 1
	g._hit(g.player.a, "Test", g.player.a.center, Vector2.UP, false)
	check(g.state == "running" and int(g.run.hp) == int(g.run.max_hp), "checkpoint respawn instead of death (state %s hp %d)" % [g.state, g.run.hp])
	check(g.adventure.cp_used and int(g.run.droplets) == drops_at_cp, "droplets restored to the checkpoint count")
	var line_y: float = g.world.checkpoint_local + g.scroll
	check(absf(line_y - g.view.y * 0.82) < 2.0, "view rewound to the checkpoint line (screen y %.0f)" % line_y)
	check(g.world.checkpoint_node != null and bool(g.world.checkpoint_node.active), "checkpoint flag raised after rewind")
	_step(g, 3.0, func() -> bool: return false)
	check(g.world.get_obstacles().size() > 2, "course re-spawned after the rewind (%d obstacles)" % g.world.get_obstacles().size())
	g.run.invuln = 0.0
	g._in_safe = false
	g.run.hp = 1
	g._hit(g.player.a, "Test", g.player.a.center, Vector2.UP, false)
	check(g.state == "dying", "second death ends the level (state %s)" % g.state)
	_step(g, 3.0, func() -> bool: return g.state == "results", true)
	var adv: Dictionary = g.end_result.get("_run", {}).get("adventure", {})
	check(not bool(adv.get("finished", true)) and int(adv.get("stars", 1)) == 0, "failed level: no stars")
	check(not AD.is_cleared("w1_5"), "failed level not cleared")
	_free_game(g)
	if fails == f0:
		pass_("game: checkpoint respawn once, then fail -> results")


func _test_game_boss() -> void:
	var f0 := fails
	AD.reset_progress()
	var g := await _new_game("w1_10")
	var ok := _step(g, 120.0, func() -> bool: return g.world.get_boss() != null)
	check(ok, "w1_10: boss appears after the approach (scroll %.0f)" % g.scroll)
	var b: Node2D = g.world.get_boss()
	check(b != null and g.adventure.get_boss() == b, "director hooked the boss")
	var phases := {}
	ok = _step(g, 240.0, func() -> bool:
		var bb: Node2D = g.world.get_boss()
		if bb != null:
			phases[int(bb.phase)] = true
			if not bb.cores.is_empty():
				bb.debug_collect_all()
		return g.state == "results")
	check(ok, "boss defeated -> results (state %s)" % g.state)
	check(phases.has(3), "boss reached phase 3 in game")
	check(g.adventure.boss_defeated and g.adventure.boss_time > 20.0, "boss fight time %.0f s" % g.adventure.boss_time)
	var adv: Dictionary = g.end_result.get("_run", {}).get("adventure", {})
	check(bool(adv.get("boss", false)) and bool(adv.get("finished", false)), "boss level cleared")
	check(AD.boss_cleared(1) and AD.is_world_unlocked(2), "world 2 opened by the boss")
	check(int(adv.get("unlocked_world", 0)) == 2, "result reports world 2 unlocked")
	_free_game(g)
	AD.reset_progress()
	if fails == f0:
		pass_("game: boss level -> 3 phases -> defeat -> world 2")
