extends RefCounted
## Pattern library (owner: world agent). Each pattern is a Dictionary:
##   {id, min_level, max_level, weight, [weight_hi], height, hard, hint, grace, kinds, build}
## build(gen, y0, lvl) -> float: spawns a band whose BOTTOM edge (the side the player meets first) is at local
## y0 and that extends upward (negative y); returns the band height actually used.
## Fairness by construction: every row keeps a free horizontal interval >= Tuning.MIN_GAP (hint "squeeze":
## >= Tuning.SQUEEZE_GAP); droplets trace the safe route; risky lines are flagged (may become rare droplets).
## Hints: "" | "squeeze" | "split" | "bounce" | "safe" | "laser" | "magnet".

const W := 720.0


func library() -> Array:
	return [
		# --- harmless / grace content ---------------------------------------------------------------------
		_p("drops_snake", 0, 14, 1.2, 520, false, "", ["block"], b_drops_snake, {"grace": true, "weight_hi": 0.35}),
		_p("block_garden", 0, 14, 1.0, 640, false, "", ["block"], b_block_garden, {"grace": true, "weight_hi": 0.5}),
		_p("bubble_rest", 0, 14, 0.5, 400, false, "safe", ["safe_bubble"], b_bubble_rest, {"grace": true, "weight_hi": 0.35}),
		_p("kick_pads", 0, 14, 0.7, 520, false, "bounce", ["bouncer"], b_kick_pads, {"grace": true, "weight_hi": 0.4}),
		# --- level 0+ ---------------------------------------------------------------------------------------
		_p("wall_gap", 0, 14, 1.2, 280, false, "", ["wall_gap"], b_wall_gap, {"weight_hi": 0.6}),
		# --- level 1+ ---------------------------------------------------------------------------------------
		_p("double_wall", 1, 14, 1.0, 600, false, "", ["wall_gap"], b_double_wall, {"weight_hi": 0.7}),
		_p("twin_lanes", 1, 14, 0.8, 620, false, "split", ["block"], b_twin_lanes, {"weight_hi": 0.5}),
		_p("mover_lanes", 1, 14, 1.0, 660, false, "", ["mover"], b_mover_lanes),
		_p("spike_ledges", 1, 14, 1.0, 660, false, "", ["spike_row"], b_spike_ledges),
		# --- level 2+ ---------------------------------------------------------------------------------------
		_p("blade_rail", 2, 14, 1.1, 400, false, "", ["blade"], b_blade_rail),
		_p("spinner", 2, 14, 1.1, 560, false, "", ["spinner"], b_spinner, {"weight_hi": 0.8}),
		_p("squeeze_gate", 2, 14, 0.9, 320, false, "squeeze", ["squeeze_gate"], b_squeeze_gate),
		_p("tunnel", 2, 14, 0.9, 640, false, "", ["tunnel"], b_tunnel),
		_p("bounce_chain", 2, 14, 0.6, 680, false, "bounce", ["bouncer"], b_bounce_chain),
		# --- level 3+ ---------------------------------------------------------------------------------------
		_p("crusher", 3, 14, 1.0, 320, false, "", ["crusher"], b_crusher),
		_p("pulse_gate", 3, 14, 1.0, 300, false, "", ["pulse_gap"], b_pulse_gate),
		_p("saw_spiral", 3, 14, 0.9, 640, false, "", ["blade"], b_saw_spiral),
		_p("squeeze_kick", 3, 14, 0.7, 560, false, "squeeze", ["squeeze_gate", "bouncer"], b_squeeze_kick),
		# --- level 4+ ---------------------------------------------------------------------------------------
		_p("magnet_bubble", 4, 14, 0.9, 640, false, "magnet", ["magnet", "safe_bubble"], b_magnet_bubble),
		_p("laser_lanes", 4, 14, 1.0, 600, false, "laser", ["laser"], b_laser_lanes),
		_p("twin_spikes", 4, 14, 0.8, 640, false, "split", ["spike_row"], b_twin_spikes),
		_p("tunnel_squeeze", 4, 14, 0.7, 560, true, "squeeze", ["tunnel"], b_tunnel_squeeze),
		# --- level 5+ ---------------------------------------------------------------------------------------
		_p("laser_sweep", 5, 14, 0.9, 640, false, "laser", ["laser"], b_laser_sweep),
		_p("spinner_pair", 5, 14, 0.9, 560, true, "", ["spinner"], b_spinner_pair),
		_p("spike_corridor", 5, 14, 0.9, 760, false, "", ["spike_row"], b_spike_corridor),
		_p("pulse_squeeze", 5, 14, 0.6, 300, true, "squeeze", ["pulse_gap"], b_pulse_squeeze),
		# --- level 6+ ---------------------------------------------------------------------------------------
		_p("blade_gauntlet", 6, 14, 0.8, 720, true, "", ["blade", "spike_row"], b_blade_gauntlet),
		_p("crusher_tunnel", 6, 14, 0.7, 760, true, "", ["crusher", "tunnel"], b_crusher_tunnel),
		_p("sliding_gap", 6, 14, 0.8, 520, true, "", ["mover"], b_sliding_gap),
		_p("bubble_magnets", 6, 14, 0.6, 560, false, "safe", ["magnet", "safe_bubble"], b_bubble_magnets),
		# --- level 7+ ---------------------------------------------------------------------------------------
		_p("magnet_river", 7, 14, 0.8, 700, true, "magnet", ["magnet"], b_magnet_river),
		_p("crusher_double", 7, 14, 0.7, 560, true, "", ["crusher"], b_crusher_double),
		# --- level 8+ ---------------------------------------------------------------------------------------
		_p("laser_blades", 8, 14, 0.8, 640, true, "laser", ["laser", "blade"], b_laser_blades),
		_p("spinner_gauntlet", 9, 14, 0.7, 800, true, "", ["spinner", "blade"], b_spinner_gauntlet),
	]


func _p(id: String, mn: int, mx: int, w: float, h: float, hard: bool, hint: String, kinds: Array, build: Callable, extra: Dictionary = {}) -> Dictionary:
	var d := {"id": id, "min_level": mn, "max_level": mx, "weight": w, "height": h, "hard": hard, "hint": hint,
		"grace": false, "kinds": kinds, "build": build}
	d.merge(extra, true)
	return d


# ---------------------------------------------------------------------------------------------------------------
# Grace / harmless
# ---------------------------------------------------------------------------------------------------------------

func b_drops_snake(gen, y0: float, _lvl: int) -> float:
	var h := 520.0
	var amp: float = gen.rf(90.0, 170.0)
	var ph: float = gen.rf(0.0, TAU)
	var cx: float = gen.rf(300.0, 420.0)
	var pts := PackedVector2Array()
	for i in 6:
		var off := 30.0 + float(i) * 94.0
		pts.append(Vector2(clampf(cx + sin(float(i) * 0.95 + ph) * amp, 90.0, W - 90.0), y0 - off))
	gen.drop_path(pts, 54.0)
	return h


func b_block_garden(gen, y0: float, _lvl: int) -> float:
	var h := 640.0
	var left_first: bool = gen.chance(0.5)
	var route := PackedVector2Array()
	route.append(Vector2(360, y0 - 20))
	for i in 3:
		var off := 130.0 + float(i) * 190.0
		var on_left := left_first == (i % 2 == 0)
		var bw: float = gen.rf(170.0, 230.0)
		var bh: float = gen.rf(70.0, 96.0)
		var bx: float = (bw * 0.5 + gen.rf(30.0, 70.0)) if on_left else (W - bw * 0.5 - gen.rf(30.0, 70.0))
		gen.add("block", y0 - off, {"x": bx, "w": bw, "h": bh})
		route.append(Vector2(W - 170.0 if on_left else 170.0, y0 - off))
	route.append(Vector2(360, y0 - h + 30))
	gen.drop_path(route, 58.0)
	return h


func b_bubble_rest(gen, y0: float, _lvl: int) -> float:
	var h := 400.0
	var c := Vector2(gen.rf(250.0, 470.0), y0 - 200.0)
	gen.add("safe_bubble", c.y, {"x": c.x, "r": 88.0, "drift": 10.0})
	gen.drop_arc(c, 132.0, -PI * 0.5 + 0.35, PI * 1.5 - 0.35, 9)
	if gen.chance(0.35):
		gen.drop(c, false, "rare")
	return h


func b_kick_pads(gen, y0: float, _lvl: int) -> float:
	var h := 520.0
	var s: String = gen.side("left")
	var sx := 1.0 if s == "left" else -1.0
	var base_x := 0.0 if s == "left" else W
	gen.add("bouncer", y0 - 140.0, {"side": s, "len": 130.0, "tilt": 38.0, "power": 1500.0})
	# droplets trace the launch arc
	var pts := PackedVector2Array()
	for i in 7:
		var f := float(i) / 6.0
		pts.append(Vector2(base_x + sx * (130.0 + f * 430.0), y0 - 140.0 - sin(f * PI * 0.75) * 260.0 - f * 60.0))
	gen.drop_path(pts, 60.0)
	gen.drop(Vector2(base_x + sx * 140.0, y0 - 40.0))
	return h


# ---------------------------------------------------------------------------------------------------------------
# Walls
# ---------------------------------------------------------------------------------------------------------------

func b_wall_gap(gen, y0: float, _lvl: int) -> float:
	var h := 280.0
	var gw: float = gen.by_level(330.0, 210.0) + gen.rf(-10.0, 10.0)
	var gx: float = gen.rf(gw * 0.5 + 30.0, W - gw * 0.5 - 30.0)
	gen.add("wall_gap", y0 - 140.0, {"gx": gx, "gw": gw, "th": 64.0})
	gen.drop_line(Vector2(gx, y0 - 20.0), Vector2(gx, y0 - 260.0), 5)
	return h


func b_double_wall(gen, y0: float, _lvl: int) -> float:
	var h := 600.0
	var gw: float = gen.by_level(300.0, 205.0)
	var ga: float = gen.X(gen.rf(gw * 0.5 + 30.0, 300.0))
	var gb: float = gen.X(gen.rf(420.0, W - gw * 0.5 - 30.0))
	gen.add("wall_gap", y0 - 130.0, {"gx": ga, "gw": gw, "th": 60.0})
	gen.add("wall_gap", y0 - 450.0, {"gx": gb, "gw": gw, "th": 60.0})
	gen.drop_path(PackedVector2Array([Vector2(ga, y0 - 20.0), Vector2(ga, y0 - 130.0), Vector2((ga + gb) * 0.5, y0 - 290.0),
		Vector2(gb, y0 - 450.0), Vector2(gb, y0 - 580.0)]), 56.0)
	return h


func b_twin_lanes(gen, y0: float, _lvl: int) -> float:
	var h := 620.0
	gen.add("block", y0 - 320.0, {"x": 360.0, "w": 120.0, "h": 440.0, "r": 40.0})
	gen.drop(Vector2(360, y0 - 30.0))
	gen.drop_line(Vector2(160, y0 - 130.0), Vector2(160, y0 - 510.0), 6)
	gen.drop_line(Vector2(560, y0 - 130.0), Vector2(560, y0 - 510.0), 6)
	gen.drop(Vector2(360, y0 - 600.0))
	return h


func b_mover_lanes(gen, y0: float, _lvl: int) -> float:
	var h := 660.0
	var w: float = gen.by_level(190.0, 240.0)
	var freq: float = gen.by_level(0.2, 0.36)
	var ph: float = gen.rf(0.0, 1.0)
	for i in 3:
		var off := 120.0 + float(i) * 210.0
		var x0 := w * 0.5 + 20.0
		var x1 := W - w * 0.5 - 20.0
		if (i % 2 == 1) != gen.mirror:
			var tmp := x0
			x0 = x1
			x1 = tmp
		gen.add("mover", y0 - off, {"x0": x0, "x1": x1, "w": w, "h": 44.0, "freq": freq, "phase": ph + float(i) * 0.33})
	for i in 2:
		var off2 := 225.0 + float(i) * 210.0
		gen.drop_line(Vector2(270, y0 - off2), Vector2(450, y0 - off2), 3)
	gen.drop(Vector2(360, y0 - 20.0))
	gen.drop(Vector2(360, y0 - 640.0))
	return h


func b_spike_ledges(gen, y0: float, _lvl: int) -> float:
	var h := 660.0
	var left_first: bool = gen.chance(0.5)
	var reach: float = gen.by_level(220.0, 300.0)
	var route := PackedVector2Array([Vector2(360, y0 - 10.0)])
	for i in 3:
		var off := 120.0 + float(i) * 210.0
		var on_left := left_first == (i % 2 == 0)
		var r := Rect2(-80.0, -26.0, reach + 80.0, 52.0) if on_left else Rect2(W - reach, -26.0, reach + 80.0, 52.0)
		var face := "right" if on_left else "left"
		var e_from: float = 0.0 if on_left else W - reach + 8.0
		var e_to: float = reach - 8.0 if on_left else W
		gen.add("spike_row", y0 - off, {"rect": r, "sh": 22.0, "edges": [{"dir": face}, {"dir": "down", "from": e_from, "to": e_to}, {"dir": "up", "from": e_from, "to": e_to}]})
		route.append(Vector2(W - 170.0 if on_left else 170.0, y0 - off))
	route.append(Vector2(360, y0 - h + 20.0))
	gen.drop_path(route, 58.0)
	return h


# ---------------------------------------------------------------------------------------------------------------
# Hazards
# ---------------------------------------------------------------------------------------------------------------

func b_blade_rail(gen, y0: float, _lvl: int) -> float:
	var h := 400.0
	var r: float = gen.by_level(38.0, 46.0)
	gen.add("blade", y0 - 200.0, {"a": Vector2(110, 0), "b": Vector2(610, 0), "r": r, "freq": gen.by_level(0.22, 0.42), "phase": gen.rf(0.0, 1.0), "spin": 10.0})
	var x: float = gen.X(gen.rf(200.0, 300.0))
	gen.drop_line(Vector2(x, y0 - 30.0), Vector2(x, y0 - 120.0), 2)
	gen.drop(Vector2(360.0, y0 - 200.0), true)
	gen.drop_line(Vector2(W - x, y0 - 280.0), Vector2(W - x, y0 - 370.0), 2)
	return h


func b_spinner(gen, y0: float, _lvl: int) -> float:
	var h := 560.0
	var cx: float = gen.rf(330.0, 390.0)
	var L: float = gen.by_level(138.0, 160.0)
	var sp: float = gen.by_level(1.3, 2.4) * (1.0 if gen.chance(0.5) else -1.0)
	gen.add("spinner", y0 - 280.0, {"cx": cx, "L": L, "arms": 2, "hw": 13.0, "speed": sp, "phase": gen.rf(0.0, TAU)})
	var sx := 1.0 if gen.chance(0.5) else -1.0
	var rr := L + 66.0
	var c := Vector2(cx, y0 - 280.0)
	gen.drop_arc(c, rr, PI * 0.5 - sx * 0.25 if sx > 0.0 else PI * 0.5 + 0.25, -PI * 0.5 + 0.25 if sx > 0.0 else PI * 1.5 - 0.25, 7)
	if L + 66.0 < 250.0 and gen.chance(0.5):
		gen.drop(c + Vector2(0, -L - 30.0), true)
	return h


func b_squeeze_gate(gen, y0: float, _lvl: int) -> float:
	var h := 320.0
	var gw: float = gen.by_level(112.0, 86.0)
	var gx: float = gen.rf(150.0, W - 150.0)
	gen.add("squeeze_gate", y0 - 160.0, {"gx": gx, "gw": gw, "th": 78.0})
	gen.drop_line(Vector2(gx, y0 - 30.0), Vector2(gx, y0 - 290.0), 5)
	return h


func b_tunnel(gen, y0: float, _lvl: int) -> float:
	var len_: float = gen.by_level(420.0, 640.0)
	var w: float = gen.by_level(270.0, 200.0)
	var amp: float = gen.by_level(30.0, 120.0)
	var c := _tunnel_centers(gen, len_, w, amp, 0.45)
	gen.add("tunnel", y0 - 20.0 - len_ * 0.5, {"len": len_, "w": w, "centers": c})
	_drop_along_centers(gen, y0 - 20.0, len_, c, 60.0)
	return len_ + 40.0


func _tunnel_centers(gen, len_: float, w: float, amp: float, max_slope: float) -> Array:
	var seg := 80.0
	var n := maxi(2, int(len_ / seg) + 1)
	var lo := w * 0.5 + 50.0
	var hi := W - w * 0.5 - 50.0
	var base: float = gen.rf(lo + amp * 0.5, hi - amp * 0.5) if hi - lo > amp else (lo + hi) * 0.5
	var ph: float = gen.rf(0.0, TAU)
	var k: float = gen.rf(0.008, 0.012)
	k = minf(k, max_slope / maxf(1.0, amp))
	var out: Array = []
	for i in n:
		var y := len_ * float(i) / float(n - 1)
		out.append(clampf(base + sin(y * k + ph) * amp * 0.5, lo, hi))
	# enforce the slope limit between samples
	var step := len_ / float(n - 1)
	for i in range(1, n):
		var d: float = out[i] - out[i - 1]
		var lim := step * max_slope
		if absf(d) > lim:
			out[i] = out[i - 1] + signf(d) * lim
	return out


func _drop_along_centers(gen, bottom: float, len_: float, c: Array, spacing: float) -> void:
	var pts := PackedVector2Array()
	var n := c.size()
	pts.append(Vector2(c[0], bottom + 30.0))
	for i in n:
		pts.append(Vector2(c[i], bottom - len_ * float(i) / float(n - 1)))
	pts.append(Vector2(c[n - 1], bottom - len_ - 30.0))
	gen.drop_path(pts, spacing)


func b_bounce_chain(gen, y0: float, _lvl: int) -> float:
	var h := 680.0
	var s: String = gen.side("left")
	for i in 3:
		var off := 110.0 + float(i) * 220.0
		var sd := s if i % 2 == 0 else ("right" if s == "left" else "left")
		var sx := 1.0 if sd == "left" else -1.0
		var bx := 0.0 if sd == "left" else W
		gen.add("bouncer", y0 - off, {"side": sd, "len": 120.0, "tilt": 36.0, "power": 1500.0})
		var pts := PackedVector2Array()
		for k in 4:
			var f := float(k + 1) / 4.0
			pts.append(Vector2(bx + sx * (150.0 + f * 330.0), y0 - off - sin(f * PI * 0.6) * 130.0))
		gen.drop_path(pts, 62.0)
	return h


func b_crusher(gen, y0: float, _lvl: int) -> float:
	var th: float = gen.by_level(110.0, 140.0)
	var h := th + 120.0
	var cx: float = gen.rf(300.0, 420.0)
	var closed: float = gen.by_level(250.0, 178.0)
	gen.add("crusher", y0 - h * 0.5, {"cx": cx, "gap_closed": closed, "gap_open": 540.0, "th": th, "period": gen.by_level(3.0, 2.2), "phase": gen.rf(0.0, 1.0)})
	gen.drop_line(Vector2(cx, y0 - 10.0), Vector2(cx, y0 - h + 10.0), 4)
	return h


func b_pulse_gate(gen, y0: float, _lvl: int) -> float:
	var h := 300.0
	var gx: float = gen.rf(230.0, 490.0)
	var wmin: float = gen.by_level(240.0, 178.0)
	gen.add("pulse_gap", y0 - 150.0, {"gx": gx, "w_min": wmin, "w_max": 400.0, "th": 62.0, "period": gen.by_level(3.2, 2.3), "phase": gen.rf(0.0, 1.0)})
	gen.drop_line(Vector2(gx, y0 - 20.0), Vector2(gx, y0 - 280.0), 5)
	return h


func b_saw_spiral(gen, y0: float, _lvl: int) -> float:
	var h := 640.0
	var r: float = gen.by_level(40.0, 46.0)
	gen.add("blade", y0 - 170.0, {"a": Vector2(gen.X(130.0), 0), "r": r, "spin": 8.0})
	gen.add("blade", y0 - 470.0, {"a": Vector2(gen.X(590.0), 0), "r": r, "spin": -8.0})
	if gen.lvl >= 6:
		gen.add("blade", y0 - 320.0, {"a": Vector2(gen.X(600.0), 0), "b": Vector2(gen.X(600.0), 0), "r": 30.0, "spin": 11.0})
	# droplet spiral between the saws, rare in the eye
	var c := Vector2(360.0, y0 - 320.0)
	var pts := PackedVector2Array()
	var turns := 1.35
	var n := 22 if gen.modifier != "rich" else 40
	var dirs := 1.0 if gen.chance(0.5) else -1.0
	for i in n:
		var f := float(i) / float(n - 1)
		var ang := PI * 0.5 + dirs * f * TAU * turns
		var rr := lerpf(150.0, 34.0, f)
		pts.append(c + Vector2(cos(ang), sin(ang)) * rr)
	for p in pts:
		gen.drop(p, false)
	gen.drop(c, true)
	gen.drop(Vector2(360.0, y0 - 30.0))
	gen.drop(Vector2(360.0, y0 - 610.0))
	return h


func b_squeeze_kick(gen, y0: float, _lvl: int) -> float:
	var h := 560.0
	var gw: float = gen.by_level(108.0, 86.0)
	var gx: float = gen.rf(260.0, 460.0)
	gen.add("bouncer", y0 - 110.0, {"side": "left", "len": 110.0, "tilt": 30.0, "power": 1400.0})
	gen.add("bouncer", y0 - 110.0, {"side": "right", "len": 110.0, "tilt": 30.0, "power": 1400.0})
	gen.add("squeeze_gate", y0 - 340.0, {"gx": gx, "gw": gw, "th": 80.0})
	gen.drop_path(PackedVector2Array([Vector2(360.0, y0 - 30.0), Vector2((360.0 + gx) * 0.5, y0 - 180.0), Vector2(gx, y0 - 270.0),
		Vector2(gx, y0 - 340.0), Vector2(gx, y0 - 520.0)]), 52.0)
	return h


func b_magnet_bubble(gen, y0: float, _lvl: int) -> float:
	var h := 640.0
	var mx: float = gen.X(190.0)
	var fr: float = gen.by_level(190.0, 240.0)
	gen.add("magnet", y0 - 250.0, {"x": mx, "r": 26.0, "field_r": fr, "strength": gen.by_level(900.0, 1500.0)})
	var bx: float = gen.X(560.0)
	gen.add("safe_bubble", y0 - 480.0, {"x": bx, "r": 84.0})
	# risky arc skimming the field edge, safe line on the far side
	var c := Vector2(mx, y0 - 250.0)
	var away := 1.0 if bx > mx else -1.0
	gen.drop_arc(c, 120.0, -PI * 0.5 - 0.6, -PI * 0.5 + 0.6, 4, true)
	gen.drop_line(Vector2(mx + away * 330.0, y0 - 40.0), Vector2(mx + away * 330.0, y0 - 330.0), 5)
	gen.drop_arc(Vector2(bx, y0 - 480.0), 128.0, PI * 0.5 + 0.5, PI * 0.5 - 0.5 + TAU, 8)
	return h


func b_laser_lanes(gen, y0: float, _lvl: int) -> float:
	var len_: float = gen.by_level(380.0, 520.0)
	var h := len_ + 80.0
	var three: bool = gen.lvl >= 7 and gen.chance(0.6)
	var xs: Array = [150.0, 360.0, 570.0] if three else [240.0, 480.0]
	var period: float = gen.by_level(3.4, 2.6)
	var on_t: float = gen.by_level(1.0, 1.25)
	var ph: float = gen.rf(0.0, period)
	var yc := y0 - 40.0 - len_ * 0.5
	for i in xs.size():
		var x: float = xs[i]
		gen.add("laser", yc, {"a": Vector2(x, len_ * 0.5), "b": Vector2(x, -len_ * 0.5), "period": period, "on": on_t,
			"phase": ph + period * float(i) / float(xs.size())})
	# droplets: one column per lane, alternating heights
	var lanes: Array = [75.0, 255.0, 465.0, 645.0] if three else [120.0, 360.0, 600.0]
	for i in lanes.size():
		var lx: float = lanes[i]
		var o0 := 60.0 + float(i % 2) * 80.0
		gen.drop_line(Vector2(lx, yc + len_ * 0.5 - o0), Vector2(lx, yc + len_ * 0.5 - o0 - 160.0), 3, i % 2 == 1)
	return h


func b_twin_spikes(gen, y0: float, _lvl: int) -> float:
	var h := 640.0
	var col_h := 420.0
	gen.add("spike_row", y0 - 320.0, {"rect": Rect2(334.0, -col_h * 0.5, 52.0, col_h), "sh": 22.0,
		"edges": [{"dir": "left"}, {"dir": "right"}, {"dir": "down"}, {"dir": "up"}]})
	gen.drop(Vector2(360, y0 - 20.0))
	gen.drop_line(Vector2(170, y0 - 130.0), Vector2(170, y0 - 510.0), 6)
	gen.drop_line(Vector2(550, y0 - 130.0), Vector2(550, y0 - 510.0), 6)
	gen.drop(Vector2(360, y0 - 620.0))
	return h


func b_tunnel_squeeze(gen, y0: float, _lvl: int) -> float:
	var len_: float = gen.by_level(360.0, 520.0)
	var w: float = gen.by_level(112.0, 86.0)
	var amp: float = gen.by_level(20.0, 80.0)
	var c := _tunnel_centers(gen, len_, w, amp, 0.3)
	gen.add("tunnel", y0 - 20.0 - len_ * 0.5, {"len": len_, "w": w, "centers": c})
	_drop_along_centers(gen, y0 - 20.0, len_, c, 64.0)
	return len_ + 40.0


func b_laser_sweep(gen, y0: float, _lvl: int) -> float:
	var h := 640.0
	var reach: float = W - gen.by_level(260.0, 192.0)
	var period: float = gen.by_level(2.9, 2.3)
	var ph: float = gen.rf(0.0, period)
	var left_first: bool = gen.chance(0.5)
	var route := PackedVector2Array([Vector2(360, y0 - 10.0)])
	for i in 3:
		var off := 110.0 + float(i) * 210.0
		var on_left := left_first == (i % 2 == 0)
		var ax := 18.0 if on_left else W - 18.0
		var bx := reach if on_left else W - reach
		gen.add("laser", y0 - off, {"a": Vector2(ax, 0), "b": Vector2(bx, 0), "emit_b": false, "period": period, "on": 1.0,
			"phase": ph + period * float(i) / 3.0})
		var open_x := (reach + W) * 0.5 if on_left else (W - reach) * 0.5
		route.append(Vector2(open_x, y0 - off))
	route.append(Vector2(360, y0 - h + 10.0))
	gen.drop_path(route, 60.0)
	return h


func b_spinner_pair(gen, y0: float, _lvl: int) -> float:
	var h := 560.0
	var L := 108.0
	var sp: float = gen.by_level(1.4, 2.3)
	var ph: float = gen.rf(0.0, TAU)
	gen.add("spinner", y0 - 270.0, {"cx": 150.0, "L": L, "hw": 12.0, "speed": sp, "phase": ph})
	gen.add("spinner", y0 - 270.0, {"cx": 570.0, "L": L, "hw": 12.0, "speed": -sp, "phase": PI - ph})
	gen.drop_path(PackedVector2Array([Vector2(360, y0 - 20.0), Vector2(360 + 30.0 * (1.0 if gen.mirror else -1.0), y0 - 150.0),
		Vector2(360, y0 - 270.0), Vector2(360 - 30.0 * (1.0 if gen.mirror else -1.0), y0 - 390.0), Vector2(360, y0 - 530.0)]), 54.0)
	gen.drop(Vector2(360, y0 - 270.0), true)
	return h


func b_spike_corridor(gen, y0: float, _lvl: int) -> float:
	var h := 760.0
	var cw: float = gen.by_level(340.0, 222.0)
	var sh := 22.0
	var seg_h := 180.0
	var seg_gap := 70.0          # open breathing row between offset segments (no diagonal pinch)
	var route := PackedVector2Array([Vector2(360, y0 - 10.0)])
	var shift: float = gen.by_level(40.0, 70.0)
	var start_dir := 1.0 if gen.chance(0.5) else -1.0
	for i in 3:
		var cc := 360.0 + start_dir * (shift if i % 2 == 0 else -shift)
		var xl := cc - cw * 0.5
		var xr := cc + cw * 0.5
		var yc := y0 - 40.0 - seg_h * 0.5 - float(i) * (seg_h + seg_gap)
		gen.add("spike_row", yc, {"rect": Rect2(-80.0, -seg_h * 0.5, xl + 80.0, seg_h), "sh": sh, "edges": [{"dir": "right"}]})
		gen.add("spike_row", yc, {"rect": Rect2(xr, -seg_h * 0.5, W + 80.0 - xr, seg_h), "sh": sh, "edges": [{"dir": "left"}]})
		route.append(Vector2(cc, yc + seg_h * 0.3))
		route.append(Vector2(cc, yc - seg_h * 0.3))
	route.append(Vector2(360, y0 - h + 10.0))
	gen.drop_path(route, 56.0)
	return h


func b_pulse_squeeze(gen, y0: float, _lvl: int) -> float:
	var h := 300.0
	var gx: float = gen.rf(220.0, 500.0)
	var wmin: float = gen.by_level(110.0, 84.0)
	gen.add("pulse_gap", y0 - 150.0, {"gx": gx, "w_min": wmin, "w_max": gen.by_level(320.0, 260.0), "th": 66.0, "period": gen.by_level(3.0, 2.4), "phase": gen.rf(0.0, 1.0)})
	gen.drop_line(Vector2(gx, y0 - 20.0), Vector2(gx, y0 - 280.0), 5)
	return h


func b_blade_gauntlet(gen, y0: float, _lvl: int) -> float:
	var h := 720.0
	var wall_h := 640.0
	gen.add("spike_row", y0 - 360.0, {"rect": Rect2(-80.0, -wall_h * 0.5, 118.0, wall_h), "sh": 22.0, "edges": [{"dir": "right"}]})
	gen.add("spike_row", y0 - 360.0, {"rect": Rect2(W - 38.0, -wall_h * 0.5, 118.0, wall_h), "sh": 22.0, "edges": [{"dir": "left"}]})
	var r: float = gen.by_level(38.0, 44.0)
	var f: float = gen.by_level(0.25, 0.42)
	var ph: float = gen.rf(0.0, 1.0)
	gen.add("blade", y0 - 190.0, {"a": Vector2(130, 0), "b": Vector2(590, 0), "r": r, "freq": f, "phase": ph})
	gen.add("blade", y0 - 470.0, {"a": Vector2(590, 0), "b": Vector2(130, 0), "r": r, "freq": f, "phase": ph + 0.25})
	gen.drop_path(PackedVector2Array([Vector2(360, y0 - 30.0), Vector2(gen.X(250.0), y0 - 110.0), Vector2(360, y0 - 330.0),
		Vector2(gen.X(470.0), y0 - 560.0), Vector2(360, y0 - 690.0)]), 58.0)
	gen.drop(Vector2(360, y0 - 190.0), true)
	return h


func b_crusher_tunnel(gen, y0: float, _lvl: int) -> float:
	var len_ := 360.0
	var w: float = gen.by_level(240.0, 205.0)
	var c := _tunnel_centers(gen, len_, w, gen.by_level(40.0, 90.0), 0.4)
	gen.add("tunnel", y0 - 20.0 - len_ * 0.5, {"len": len_, "w": w, "centers": c})
	_drop_along_centers(gen, y0 - 20.0, len_, c, 60.0)
	var exit_x: float = c[c.size() - 1]
	var th := 120.0
	var cy := y0 - 20.0 - len_ - 90.0 - th * 0.5
	gen.add("crusher", cy, {"cx": exit_x, "gap_closed": maxf(185.0, w - 10.0), "gap_open": 560.0, "th": th, "period": gen.by_level(2.8, 2.2), "phase": gen.rf(0.0, 1.0)})
	gen.drop_line(Vector2(exit_x, cy + th * 0.5), Vector2(exit_x, cy - th * 0.5 - 40.0), 3)
	return 20.0 + len_ + 90.0 + th + 50.0


func b_sliding_gap(gen, y0: float, _lvl: int) -> float:
	var h := 520.0
	var gw: float = gen.by_level(270.0, 205.0)
	var f: float = gen.by_level(0.18, 0.3)
	var ph: float = gen.rf(0.0, 1.0)
	var pw := 900.0
	var gmin := gw * 0.5 + 40.0
	var gmax := W - gw * 0.5 - 40.0
	for i in 2:
		var off := 140.0 + float(i) * 240.0
		var phi := ph + float(i) * 0.5
		gen.add("mover", y0 - off, {"x0": gmin - gw * 0.5 - pw * 0.5, "x1": gmax - gw * 0.5 - pw * 0.5, "w": pw, "h": 56.0, "freq": f, "phase": phi, "track": false})
		gen.add("mover", y0 - off, {"x0": gmin + gw * 0.5 + pw * 0.5, "x1": gmax + gw * 0.5 + pw * 0.5, "w": pw, "h": 56.0, "freq": f, "phase": phi, "track": false})
	gen.drop_line(Vector2(300, y0 - 260.0), Vector2(420, y0 - 260.0), 3, true)
	gen.drop(Vector2(360, y0 - 30.0))
	gen.drop(Vector2(360, y0 - 500.0))
	return h


func b_bubble_magnets(gen, y0: float, _lvl: int) -> float:
	var h := 560.0
	var cy := y0 - 280.0
	gen.add("safe_bubble", cy, {"x": 360.0, "r": 86.0})
	var st: float = gen.by_level(800.0, 1300.0)
	gen.add("magnet", cy - 150.0, {"x": 110.0, "r": 24.0, "field_r": 170.0, "strength": st})
	gen.add("magnet", cy + 150.0, {"x": 610.0, "r": 24.0, "field_r": 170.0, "strength": st})
	gen.drop_arc(Vector2(360.0, cy), 132.0, 0.0, TAU - TAU / 10.0, 10)
	gen.drop(Vector2(360.0, cy), false, "rare" if gen.chance(0.3) else "")
	return h


func b_magnet_river(gen, y0: float, _lvl: int) -> float:
	var h := 700.0
	var fr: float = gen.by_level(210.0, 240.0)
	var st: float = gen.by_level(1100.0, 1700.0)
	var a_x: float = gen.X(150.0)
	var b_x: float = gen.X(570.0)
	gen.add("magnet", y0 - 180.0, {"x": a_x, "r": 26.0, "field_r": fr, "strength": st, "orbit": 30.0, "orbit_freq": 0.2})
	gen.add("magnet", y0 - 500.0, {"x": b_x, "r": 26.0, "field_r": fr, "strength": st, "orbit": 30.0, "orbit_freq": 0.23})
	gen.drop_path(PackedVector2Array([Vector2(360, y0 - 20.0), Vector2(gen.X(470.0), y0 - 180.0), Vector2(360, y0 - 340.0),
		Vector2(gen.X(250.0), y0 - 500.0), Vector2(360, y0 - 680.0)]), 56.0, true)
	return h


func b_crusher_double(gen, y0: float, _lvl: int) -> float:
	var th := 110.0
	var h := 560.0
	var cx: float = gen.rf(320.0, 400.0)
	var period: float = gen.by_level(2.8, 2.3)
	var ph: float = gen.rf(0.0, 1.0)
	var closed: float = gen.by_level(220.0, 180.0)
	gen.add("crusher", y0 - 120.0, {"cx": cx, "gap_closed": closed, "gap_open": 540.0, "th": th, "period": period, "phase": ph})
	gen.add("crusher", y0 - 400.0, {"cx": cx, "gap_closed": closed, "gap_open": 540.0, "th": th, "period": period, "phase": ph + 0.5})
	gen.drop_line(Vector2(cx, y0 - 20.0), Vector2(cx, y0 - 540.0), 8)
	return h


func b_laser_blades(gen, y0: float, _lvl: int) -> float:
	var len_ := 520.0
	var h := len_ + 100.0
	var yc := y0 - 50.0 - len_ * 0.5
	var period: float = gen.by_level(2.8, 2.3)
	gen.add("laser", yc, {"a": Vector2(360, len_ * 0.5), "b": Vector2(360, -len_ * 0.5), "period": period, "on": 1.1, "phase": gen.rf(0.0, period)})
	var r := 38.0
	var f: float = gen.by_level(0.25, 0.38)
	gen.add("blade", yc + 120.0, {"a": Vector2(gen.X(90.0), 0), "b": Vector2(gen.X(280.0), 0), "r": r, "freq": f, "phase": gen.rf(0.0, 1.0)})
	gen.add("blade", yc - 130.0, {"a": Vector2(gen.X(440.0), 0), "b": Vector2(gen.X(630.0), 0), "r": r, "freq": f, "phase": gen.rf(0.0, 1.0)})
	gen.drop_line(Vector2(gen.X(560.0), yc + len_ * 0.5 - 20.0), Vector2(gen.X(560.0), yc + 40.0), 4)
	gen.drop_line(Vector2(gen.X(160.0), yc - 10.0), Vector2(gen.X(160.0), yc - len_ * 0.5 + 20.0), 4)
	return h


func b_spinner_gauntlet(gen, y0: float, _lvl: int) -> float:
	var h := 800.0
	var sp: float = gen.by_level(1.6, 2.4)
	var L := 140.0
	var c1: float = gen.X(250.0)
	var c2: float = gen.X(470.0)
	gen.add("spinner", y0 - 180.0, {"cx": c1, "L": L, "hw": 12.0, "speed": sp, "phase": gen.rf(0.0, TAU)})
	gen.add("blade", y0 - 400.0, {"a": Vector2(gen.X(130.0), 0), "b": Vector2(gen.X(330.0), 0), "r": 34.0, "freq": 0.3, "phase": gen.rf(0.0, 1.0)})
	gen.add("spinner", y0 - 620.0, {"cx": c2, "L": L, "hw": 12.0, "speed": -sp, "phase": gen.rf(0.0, TAU)})
	gen.drop_path(PackedVector2Array([Vector2(gen.X(560.0), y0 - 30.0), Vector2(gen.X(590.0), y0 - 180.0), Vector2(gen.X(470.0), y0 - 400.0),
		Vector2(gen.X(300.0), y0 - 520.0), Vector2(gen.X(160.0), y0 - 620.0), Vector2(gen.X(260.0), y0 - 780.0)]), 58.0)
	return h
