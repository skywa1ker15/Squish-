extends SceneTree
## World/generator tests (owner: world agent).
## Usage: godot --headless --path . -s res://tests/test_generator.gd [-- <seeds> <seed_offset> <lvl_from> <lvl_to>]
## 1. Pattern library sanity.  2. Fairness sweep: for every seed x level, simulate ~6 screens at the level's scroll
## speed with t-step 0.1 s; at every sampled screen row the union of solid+hazard shapes must leave a free
## horizontal interval >= MIN_GAP (>= SQUEEZE_GAP on rows of "squeeze" bands); no pattern repeats within 3;
## never two hard patterns in a row; no NaN.  3. Droplet field: collection emits exactly once, magnet drift,
## hearts only while hp_missing.  4. Events: every run starts one world event (droplet_rain / rush at 1.35x speed /
## gauntlet / chaser) after the grace period; rows stay fair (the screen-anchored chaser is excluded from the row
## check but must stay within 260 px of the screen bottom); gauntlet/chaser end by themselves.

const Patterns := preload("res://scripts/world/patterns.gd")
const ROW_STEP := 12.0
const DT := 0.1
const SCREENS := 6.0
const MODS := ["none", "none", "rich", "bouncy", "magnet_storm", "split_frenzy", "none"]
const EVENTS := ["droplet_rain", "rush", "gauntlet", "chaser"]
const EVENT_AT := 8.0

var fails := 0
var rows: Array = []
var row_sq: PackedByteArray = PackedByteArray()
var gen_usec := 0
var check_usec := 0
var steps := 0
var worst := {}          ## pattern id -> min free width seen
var hard_ids := {}


func _fail(msg: String) -> void:
	fails += 1
	if fails <= 40:
		print("FAIL ", msg)


func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var seeds := int(args[0]) if args.size() > 0 else 200
	var seed_off := int(args[1]) if args.size() > 1 else 0
	var l0 := int(args[2]) if args.size() > 2 else 0
	var l1 := int(args[3]) if args.size() > 3 else Tuning.MAX_LEVEL
	_test_library()
	if seed_off == 0:
		_test_kinds()
		_test_droplets()
		_test_hearts()
	var t0 := Time.get_ticks_msec()
	var runs := 0
	for lvl in range(l0, l1 + 1):
		for s in seeds:
			_run(1000 + (s + seed_off) * 7919 + lvl * 104729, lvl, s + seed_off)
			runs += 1
	var ms := Time.get_ticks_msec() - t0
	var ids := worst.keys()
	ids.sort()
	var line := ""
	for id in ids:
		line += "%s=%d " % [id, int(worst[id])]
	print("MIN_FREE_BY_PATTERN ", line)
	print("RUNS %d (levels %d..%d, %d seeds) in %d ms; generator update+register avg %.1f us/step over %d steps; checks %.1f s" % [
		runs, l0, l1, seeds, ms, float(gen_usec) / maxf(1.0, float(steps)), steps, float(check_usec) / 1e6])
	if fails == 0:
		print("PASS test_generator")
	else:
		print("FAIL test_generator: %d failures" % fails)
	quit(0 if fails == 0 else 1)


func _test_library() -> void:
	var lib: Array = Patterns.new().library()
	if lib.size() < 24:
		_fail("library has only %d patterns" % lib.size())
	var seen := {}
	var hints := ["", "squeeze", "split", "bounce", "safe", "laser", "magnet"]
	for p in lib:
		for key in ["id", "min_level", "max_level", "weight", "height", "hard", "hint", "build", "kinds"]:
			if not p.has(key):
				_fail("pattern %s lacks %s" % [p.get("id", "?"), key])
		if seen.has(p.id):
			_fail("duplicate pattern id " + p.id)
		seen[p.id] = true
		if not hints.has(p.hint):
			_fail("pattern %s has unknown hint %s" % [p.id, p.hint])
		if p.hint == "squeeze" and int(p.min_level) < 2:
			_fail("squeeze pattern %s below level 2" % p.id)
		if p.hard:
			hard_ids[p.id] = true
	var multi := 0
	for p in lib:
		if (p.kinds as Array).size() > 1:
			multi += 1
	print("library: %d patterns, %d multi-kind combos, %d hard" % [lib.size(), multi, hard_ids.size()])
	if fails == 0:
		print("PASS library")


func _run(sd: int, lvl: int, idx: int) -> void:
	var gen := LevelGenerator.new()
	get_root().add_child(gen)
	var theme: String = ThemeStyles.IDS[idx % ThemeStyles.IDS.size()]
	var mod: String = MODS[(idx + lvl) % MODS.size()]
	gen.setup(sd, theme, mod)
	var order: Array[String] = []
	gen.pattern_started.connect(func(id: String, _f: bool, _h: String) -> void: order.append(id))
	var view := Rect2(0, 0, 720, 1280)
	var speed := minf(Tuning.SCROLL_MAX, Tuning.SCROLL_BASE + Tuning.SCROLL_PER_LEVEL * lvl)
	if mod == "none" and idx % 5 == 4:
		speed = minf(Tuning.SCROLL_MAX * 1.15, speed * 1.2)   # "speed"-like variation
	var scroll := 0.0
	var time := 0.0
	var cw := CollisionWorld.new()
	var nrows := int(view.size.y / ROW_STEP) + 1
	if rows.size() != nrows:
		rows.resize(nrows)
		for i in nrows:
			rows[i] = []
		row_sq.resize(nrows)
	var ev: String = EVENTS[(idx + lvl * 3) % EVENTS.size()]
	var ctx := "seed=%d lvl=%d theme=%s mod=%s ev=%s" % [sd, lvl, theme, mod, ev]
	var ev_dur := -1.0
	var ev_end := -1.0
	var base_speed := speed
	while scroll < SCREENS * view.size.y:
		time += DT
		if ev_dur < 0.0 and time >= EVENT_AT:
			ev_dur = float(gen.start_event(ev))
			if ev_dur <= 0.0:
				_fail("%s: start_event returned %.1f" % [ctx, ev_dur])
			if ev == "chaser" and gen.get_chaser() == null:
				_fail("%s: chaser event exposes no chaser node" % ctx)
		if ev_dur > 0.0 and ev_end < 0.0 and gen.current_event == "":
			ev_end = time
		if ev_dur > 0.0 and ev_end < 0.0 and time > EVENT_AT + ev_dur + 1.0 and ev != "gauntlet":
			gen.end_event()           # the game ends timed events
		speed = base_speed * (1.35 if gen.current_event == "rush" else 1.0)
		scroll += speed * DT
		gen.position.y = scroll
		var u0 := Time.get_ticks_usec()
		gen.update_world(DT, scroll, speed, float(lvl), view, time < Tuning.GRACE_SECONDS)
		cw.clear()
		gen.register_collisions(cw, view)
		var u1 := Time.get_ticks_usec()
		gen_usec += u1 - u0
		steps += 1
		_check_rows(cw, view, ctx, time)
		check_usec += Time.get_ticks_usec() - u1
		if fails > 40:
			break
	if ev == "gauntlet" and ev_dur > 0.0 and ev_end < 0.0 and time > EVENT_AT + ev_dur + 6.0:
		_fail("%s: gauntlet did not finish (expected %.1f s, ran %.1f s)" % [ctx, ev_dur, time - EVENT_AT])
	if ev == "chaser" and ev_end < 0.0 and time > EVENT_AT + ev_dur + 4.0:
		_fail("%s: chaser event never cleared" % ctx)
	# pattern order rules
	for i in order.size():
		for j in range(maxi(0, i - 3), i):
			if order[j] == order[i]:
				_fail("%s: pattern %s repeats within 3 (%s)" % [ctx, order[i], str(order.slice(maxi(0, i - 3), i + 1))])
		if i > 0 and hard_ids.has(order[i]) and hard_ids.has(order[i - 1]):
			_fail("%s: two hard patterns in a row %s, %s" % [ctx, order[i - 1], order[i]])
	if order.size() < 4:
		_fail("%s: only %d patterns announced" % [ctx, order.size()])
	get_root().remove_child(gen)
	gen.free()


func _check_rows(cw: CollisionWorld, view: Rect2, ctx: String, time: float) -> void:
	var nrows := rows.size()
	for i in nrows:
		(rows[i] as Array).clear()
		row_sq[i] = 0
	for lst in [cw.solids, cw.hazards]:
		for e in lst:
			var s: Dictionary = e.shape
			var r: Rect2 = e.rect
			if e.obstacle != null and e.obstacle.kind == "chaser":
				if r.position.y < view.end.y - 260.0:
					_fail("%s: chaser top %.0f too high" % [ctx, r.position.y])
				continue
			if not (is_finite(r.position.x) and is_finite(r.position.y) and is_finite(r.size.x) and is_finite(r.size.y)):
				_fail("%s: NaN/INF shape from %s" % [ctx, e.obstacle.kind if e.obstacle else "?"])
				continue
			var i0 := maxi(0, int(ceil((r.position.y - view.position.y) / ROW_STEP)))
			var i1 := mini(nrows - 1, int(floor((r.end.y - view.position.y) / ROW_STEP)))
			var sq := 1 if (e.obstacle != null and e.obstacle.band_hint == "squeeze") else 0
			for i in range(i0, i1 + 1):
				var y := view.position.y + float(i) * ROW_STEP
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
		var need := Tuning.SQUEEZE_GAP if row_sq[i] == 1 else Tuning.MIN_GAP
		if free < need:
			var who := _who(cw, view.position.y + float(i) * ROW_STEP)
			_fail("%s t=%.1f row y=%.0f free=%.1f < %.0f (%s)" % [ctx, time, view.position.y + float(i) * ROW_STEP, free, need, who])
		_note(cw, view.position.y + float(i) * ROW_STEP, free)


func _note(cw: CollisionWorld, y: float, free: float) -> void:
	for lst in [cw.solids, cw.hazards]:
		for e in lst:
			var r: Rect2 = e.rect
			if y >= r.position.y and y <= r.end.y and e.obstacle != null:
				var id: String = e.obstacle.band_id
				if not worst.has(id) or worst[id] > free:
					worst[id] = free
				return


func _who(cw: CollisionWorld, y: float) -> String:
	var out := ""
	for lst in [cw.solids, cw.hazards]:
		for e in lst:
			var r: Rect2 = e.rect
			if y >= r.position.y and y <= r.end.y and e.obstacle != null:
				out += "%s/%s[%.0f..%.0f] " % [e.obstacle.band_id, e.obstacle.kind, r.position.x, r.end.x]
	return out


## Horizontal slice of a shape at row y: Vector2(x_min, x_max) or (1, 0) if empty.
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
			var x: float
			if absf(q.y - p.y) < 0.0001:
				lo = minf(lo, minf(p.x, q.x))
				hi = maxf(hi, maxf(p.x, q.x))
				continue
			x = p.x + (q.x - p.x) * (y - p.y) / (q.y - p.y)
			lo = minf(lo, x)
			hi = maxf(hi, x)
	return Vector2(lo, hi) if lo <= hi else Vector2(1, 0)


# ---------------------------------------------------------------------------------------------------------------

func _test_kinds() -> void:
	var holder := Node2D.new()
	holder.position = Vector2(0, 600)
	get_root().add_child(holder)
	var st: Dictionary = ThemeStyles.get_style("candy")
	var defaults := {
		"block": {}, "wall_gap": {}, "squeeze_gate": {"gw": 80.0}, "tunnel": {"len": 400.0, "w": 180.0, "centers": [300.0, 340.0, 380.0]},
		"spinner": {}, "blade": {"a": Vector2(120, 0), "b": Vector2(600, 0)}, "mover": {}, "crusher": {}, "pulse_gap": {},
		"bouncer": {}, "magnet": {}, "laser": {}, "safe_bubble": {}, "spike_row": {},
		"jelly_wall": {"x0": -60.0, "x1": 420.0}, "chomper": {}, "ring_gate": {}, "fan": {}, "goo_puddle": {}, "rain": {}, "chaser": {},
	}
	var hazards := ["spinner", "blade", "crusher", "magnet", "laser", "spike_row", "chomper", "ring_gate", "rain", "chaser"]
	for kind in LevelGenerator.KIND_SCRIPTS:
		var o: Node2D = (LevelGenerator.KIND_SCRIPTS[kind] as GDScript).new()
		holder.add_child(o)
		o.prepare(kind, 5, "test", "")
		o.setup(defaults.get(kind, {}), st, 7.0)
		if o.display_name == "Obstacle" or o.display_name == "":
			_fail("%s has no display_name" % kind)
		if o.hazard_kind != hazards.has(kind):
			_fail("%s hazard_kind=%s" % [kind, o.hazard_kind])
		var cw := CollisionWorld.new()
		var any_haz := false
		var any_reg := false
		var warn_before := -1.0
		var last_warn := -100.0
		var bad_fire := false
		for step in 80:
			o.scroll_speed = 200.0
			o.tick(0.1)
			cw.clear()
			o.register(cw)
			var n: int = cw.solids.size() + cw.hazards.size() + cw.bouncers.size() + cw.safe_zones.size() + cw.fields.size()
			if n > 0:
				any_reg = true
			if not cw.hazards.is_empty():
				any_haz = true
			for e in cw.solids:
				if not (e.rect as Rect2).position.is_finite() or not (e.vel as Vector2).is_finite():
					_fail("%s produced non-finite solid" % kind)
				if absf((e.vel as Vector2).y - 200.0) > 0.01:
					_fail("%s solid vel.y does not include scroll speed" % kind)
			if kind == "laser":
				var stt: Array = o.state_at(o.t)
				if int(stt[0]) == 1:
					last_warn = o.t
				var firing := not cw.hazards.is_empty()
				if firing and o.t - last_warn > 0.25 and step > 0 and not bad_fire:
					# firing must directly follow a warning phase
					var prev: Array = o.state_at(o.t - 0.95)
					if int(prev[0]) != 1 and int(prev[0]) != 2:
						bad_fire = true
						_fail("laser fired without a preceding warning")
		if not any_reg:
			_fail("%s registered nothing" % kind)
		if hazards.has(kind) and kind != "magnet" and not any_haz:
			_fail("%s never registered a hazard" % kind)
	# smash(): hazards and breakables break (no collisions afterwards), plain solids refuse
	for kind in ["jelly_wall", "spinner", "chomper", "block"]:
		var so: Node2D = (LevelGenerator.KIND_SCRIPTS[kind] as GDScript).new()
		holder.add_child(so)
		so.prepare(kind, 3, "test", "")
		so.setup(defaults.get(kind, {}), st, 4.0)
		so.tick(0.5)
		var broke: bool = so.smash(so.to_global(Vector2(200, 0)))
		if broke != (kind != "block"):
			_fail("%s smash() returned %s" % [kind, broke])
		so.bump(so.to_global(Vector2(200, 0)), 1.0)
		for k in 12:
			so.tick(0.1)
		var cw2 := CollisionWorld.new()
		so.register(cw2)
		if broke and cw2.solids.size() + cw2.hazards.size() > 0:
			_fail("%s still collides after smash" % kind)
	# chaser: retreat() sinks it and it reports done
	var ch: Node2D = (LevelGenerator.KIND_SCRIPTS["chaser"] as GDScript).new()
	holder.add_child(ch)
	ch.prepare("chaser", 1, "test", "")
	ch.setup({}, st, 5.0)
	ch.anchor(1280.0)
	for k in 40:
		ch.tick(0.1)
	if ch.top_y() > -150.0:
		_fail("chaser did not rise (top %.0f)" % ch.top_y())
	ch.retreat()
	for k in 15:
		ch.tick(0.1)
	if not ch.is_done():
		_fail("chaser not done after retreat()")
	# slot APIs are screen-space
	var sg: Node2D = (LevelGenerator.KIND_SCRIPTS["squeeze_gate"] as GDScript).new()
	holder.add_child(sg)
	sg.prepare("squeeze_gate", 1, "test", "")
	sg.setup({"gx": 300.0, "gw": 80.0}, st, 3.0)
	var yr: Vector2 = sg.slot_y_range()
	if absf(sg.get_slot_center_x() - 300.0) > 0.5 or yr.x > 600.0 or yr.y < 600.0 or yr.x >= yr.y:
		_fail("squeeze_gate slot API not in screen space: x=%.1f y=%s" % [sg.get_slot_center_x(), str(yr)])
	# crusher: the warning state immediately precedes closing
	var cr: Node2D = (LevelGenerator.KIND_SCRIPTS["crusher"] as GDScript).new()
	holder.add_child(cr)
	cr.prepare("crusher", 1, "test", "")
	cr.setup({"period": 2.6}, st, 3.0)
	var prev_state := 0
	for i in 400:
		var stt2: Array = cr.state_at(float(i) * 0.01)
		var s2: int = stt2[1]
		if s2 == 2 and prev_state != 2 and prev_state != 1:
			_fail("crusher closed without warning (prev state %d)" % prev_state)
		prev_state = s2
	# bouncer reacts to a blob touching its pad
	var bo: Node2D = (LevelGenerator.KIND_SCRIPTS["bouncer"] as GDScript).new()
	holder.add_child(bo)
	bo.prepare("bouncer", 1, "test", "")
	bo.setup({"side": "left"}, st, 3.0)
	bo.tick(0.5)
	var fake := Blob.new()
	fake.radius = 46.0
	fake.center = bo.to_global(bo.pc + bo.nrm * 50.0)
	bo.observe_blobs([fake])
	if bo._bounce_t > 0.01:
		_fail("bouncer did not react to a touching blob")
	fake.free()
	holder.free()
	if fails == 0:
		print("PASS obstacle kinds (registration, scroll velocity, telegraphs, names)")


func _test_droplets() -> void:
	var holder := Node2D.new()
	holder.position = Vector2(0, 500)        # world scrolled by 500 px
	get_root().add_child(holder)
	var df := DropletField.new()
	holder.add_child(df)
	df.setup("candy", 42)
	var blob := Blob.new()
	blob.radius = Tuning.BLOB_RADIUS
	blob.center = Vector2(360, 900)
	var pts := PackedVector2Array()
	for i in 20:
		var a := TAU * float(i) / 20.0
		pts.append(blob.center + Vector2(cos(a), sin(a)) * blob.radius)
	blob.points = pts
	var count := [0]
	var got_pos := [Vector2.ZERO]
	df.collected.connect(func(kind: String, pos: Vector2, _c: Color, b: Blob) -> void:
		count[0] += 1
		got_pos[0] = pos
		if not ["rare", "common"].has(kind) or b != blob:
			_fail("droplet collected with wrong kind/blob: " + kind))
	# droplet right on the blob (local = screen - 500)
	df.spawn("rare", Vector2(360, 400))
	# droplet inside magnet range but outside the blob
	df.spawn("common", Vector2(360 + 120, 400))
	# far droplet
	df.spawn("common", Vector2(60, 0))
	var far_start := Vector2(480, 400)
	df.update_field(1.0 / 60.0, [blob], Rect2(0, 0, 720, 1280))
	if count[0] != 1:
		_fail("expected 1 collect on first frame, got %d" % count[0])
	if got_pos[0].distance_to(Vector2(360, 900)) > 1.0:
		_fail("collected pos not in screen coords: %s" % str(got_pos[0]))
	for f in 5:
		df.update_field(1.0 / 60.0, [blob], Rect2(0, 0, 720, 1280))
	if count[0] != 1:
		_fail("rare droplet emitted %d times" % count[0])
	var near_now := df.get_positions()
	var moved := false
	for p in near_now:
		if p.y == 400.0 and p.x < far_start.x - 2.0:
			moved = true
		if absf(p.y - 400.0) < 40.0 and p.x < far_start.x - 2.0:
			moved = true
	# run until absorbed: the magnetised droplet must also be collected exactly once
	for f in 120:
		df.update_field(1.0 / 60.0, [blob], Rect2(0, 0, 720, 1280))
	if count[0] != 2:
		_fail("magnet droplet not collected exactly once (count=%d)" % count[0])
	if df.active_count() != 1:
		_fail("expected only the far droplet to remain, active=%d" % df.active_count())
	if not moved:
		_fail("magnet drift did not move the nearby droplet")
	# despawn below view
	holder.position.y = 2000.0
	df.update_field(1.0 / 60.0, [blob], Rect2(0, 0, 720, 1280))
	if df.active_count() != 0:
		_fail("droplet below the view not despawned")
	# freed blob while absorbing must not crash
	holder.position.y = 500.0
	df.spawn("common", Vector2(360, 400))
	df.update_field(1.0 / 60.0, [blob], Rect2(0, 0, 720, 1280))
	blob.free()
	for f in 3:
		df.update_field(1.0 / 60.0, [], Rect2(0, 0, 720, 1280))
	if df.active_count() != 0:
		_fail("absorbing droplet with freed blob not cleaned up")
	holder.free()
	if fails == 0:
		print("PASS droplets (collect once, magnet drift, despawn)")


func _test_hearts() -> void:
	var view := Rect2(0, 0, 720, 1280)
	for hurt in [false, true]:
		var gen := LevelGenerator.new()
		get_root().add_child(gen)
		gen.setup(777, "candy", "none")
		var hearts := 0
		var scroll := 0.0
		var t := 0.0
		gen.hp_missing = hurt
		while t < 60.0:
			t += DT
			scroll += 200.0 * DT
			gen.position.y = scroll
			gen.update_world(DT, scroll, 200.0, 3.0, view, false)
			gen.hp_missing = hurt
			hearts = maxi(hearts, gen.droplets.count_kind("heart"))
		if not hurt and hearts > 0:
			_fail("heart spawned while hp is full")
		if hurt and hearts == 0:
			_fail("no heart spawned in 60 s while hurt")
		get_root().remove_child(gen)
		gen.free()
	if fails == 0:
		print("PASS hearts only when hp_missing")
