extends Node2D
## Near parallax depth layer + ambient creature events for GameBackground (drawn behind the world, above
## the far background and ambient motes). Near elements live in the side columns (the centre column stays
## calm for gameplay) and move FASTER than the background with scroll; every 6-14 s a themed creature /
## event crosses (fish school, bird flock, comet, butterflies, glint cascade, fireballs...).
## All sprites from the shared FX atlas: this node (normal blend) + the additive "Glow" child = 2 batches.

const U := preload("res://scripts/fx/fx_util.gd")
const B := preload("res://scripts/fx/atlas_baker.gd")

const MAX_NEAR := 14
const MAX_AGENTS := 16
# agent flags
const A_GLOW := 1
const A_FLAP_Y := 2       ## bird: wing flap = y scale oscillates through 0 (wings up/down)
const A_FLAP_X := 4       ## butterfly: x scale flutter
const A_GRAV := 8
const A_ORIENT := 16      ## rotate along velocity (comets, fireballs, lasers)
const A_POP := 32         ## glint: pops in/out over its life
const A_WIGGLE := 64      ## fish: sine wiggle + flip by direction
const A_FLIPX := 128      ## mirror by horizontal direction

## near element configs per theme: [sprite, count, size_min, size_max, colors, alpha_min, alpha_max,
##   vy_min, vy_max, parallax_min, parallax_max, spin, glow, aspect (hy/hx), sway, edge(0 side bands, 1 extreme edges)]
const NEAR := {
	"candy": [
		[B.CAPSULE, 5, 15.0, 24.0, ["ff6fa8", "3fd8b4", "ffd23f", "5ab8ff", "a27bff", "ffffff"], 0.6, 0.9, 70.0, 130.0, 0.55, 0.85, 1.4, false, 1.0, 18.0, 0],
		[B.CLOUD, 3, 70.0, 115.0, ["ffffff", "ffd6ea", "fff0f7"], 0.4, 0.6, 10.0, 22.0, 0.35, 0.5, 0.0, false, 0.62, 6.0, 1],
	],
	"bubble": [
		[B.BUBBLE, 6, 22.0, 46.0, ["ffffff", "c9f6ff", "ffd6f5"], 0.55, 0.85, -90.0, -50.0, 0.5, 0.75, 0.0, false, 1.0, 22.0, 0],
	],
	"neon": [
		[B.STREAK, 5, 90.0, 190.0, ["ff3fd1", "22e4ff", "8b4dff"], 0.45, 0.8, 650.0, 1050.0, 0.8, 1.0, 0.0, true, 0.035, 0.0, 0],
		[B.DIAMOND, 3, 5.0, 9.0, ["22e4ff", "ff3fd1"], 0.5, 0.8, 40.0, 70.0, 0.7, 0.9, 1.0, true, 1.0, 6.0, 0],
	],
	"ocean": [
		[B.BUBBLE, 5, 10.0, 22.0, ["d8fbff", "b8ffd9"], 0.5, 0.8, -140.0, -70.0, 0.5, 0.75, 0.0, false, 1.0, 16.0, 0],
		[B.SOFT, 3, 40.0, 70.0, ["8ff5ea", "c8fbff"], 0.1, 0.18, -15.0, -5.0, 0.4, 0.6, 0.0, true, 1.0, 8.0, 0],
	],
	"galaxy": [
		[B.SPARKLE, 5, 8.0, 15.0, ["ffffff", "c9d8ff", "ffd6fb", "fff3b0"], 0.55, 0.95, 20.0, 45.0, 0.6, 0.9, 0.3, true, 1.0, 0.0, 0],
		[B.SOFT, 2, 60.0, 100.0, ["a24dff", "3d7bff"], 0.08, 0.14, 8.0, 16.0, 0.3, 0.45, 0.0, true, 1.0, 0.0, 1],
	],
	"jungle": [
		[B.LEAF, 5, 26.0, 46.0, ["2f6a32", "3f8f3a", "245a2a", "4f9a3a"], 0.8, 0.95, 45.0, 85.0, 0.55, 0.85, 0.9, false, 1.0, 34.0, 1],
	],
	"crystal": [
		[B.SHARD, 5, 26.0, 46.0, ["b9f6ff", "ffc9f7", "e6ddff"], 0.45, 0.7, 15.0, 35.0, 0.55, 0.8, 0.25, false, 1.0, 4.0, 1],
		[B.SPARKLE, 4, 10.0, 18.0, ["ffffff", "b9f6ff"], 0.8, 1.0, 15.0, 35.0, 0.55, 0.8, 0.0, true, 1.0, 0.0, 0],
	],
	"sunset": [
		[B.CLOUD, 3, 70.0, 115.0, ["ffd0a0", "ffb3c8", "fff0b8"], 0.3, 0.48, 8.0, 20.0, 0.3, 0.45, 0.0, false, 0.6, 6.0, 1],
		[B.SOFT, 4, 4.0, 8.0, ["fff0b8", "ffd08a"], 0.45, 0.7, -25.0, -10.0, 0.5, 0.7, 0.0, true, 1.0, 10.0, 0],
	],
	"aurora": [
		[B.SNOWFLAKE, 7, 9.0, 17.0, ["ffffff", "e0f4ff", "c8ffe8"], 0.55, 0.85, 90.0, 160.0, 0.6, 0.9, 0.8, false, 1.0, 16.0, 0],
	],
	"lava": [
		[B.SMOKE, 3, 60.0, 100.0, ["2a0a06", "3a1510", "1e0604"], 0.3, 0.45, -40.0, -20.0, 0.3, 0.5, 0.2, false, 1.0, 10.0, 1],
		[B.DISC, 5, 3.0, 6.0, ["ffb02e", "ff6a1a", "ffe07a"], 0.7, 1.0, -210.0, -120.0, 0.6, 0.9, 0.0, true, 1.0, 26.0, 0],
	],
}
const EVENTS := {
	"candy": "candy", "bubble": "bubbles", "neon": "laser", "ocean": "fish", "galaxy": "comet",
	"jungle": "butterflies", "crystal": "glints", "sunset": "birds", "aurora": "shooting", "lava": "fireballs",
}

var theme_id := "candy"
var area := Rect2(0, 0, 720, 1280)
var pulse := 0.0
var fever := 0.0

# near elements
var _n := 0
var _p := PackedVector2Array()
var _v := PackedVector2Array()
var _sz := PackedFloat32Array()
var _rot := PackedFloat32Array()
var _spin := PackedFloat32Array()
var _ph := PackedFloat32Array()
var _a := PackedFloat32Array()
var _par := PackedFloat32Array()
var _cfg := PackedInt32Array()
var _col := PackedColorArray()
var _cfgs: Array = []

# creature / event agents
var _ep := PackedVector2Array()
var _ev := PackedVector2Array()
var _esz := PackedFloat32Array()
var _elife := PackedFloat32Array()
var _emax := PackedFloat32Array()
var _edelay := PackedFloat32Array()
var _eph := PackedFloat32Array()
var _espr := PackedInt32Array()
var _eflags := PackedInt32Array()
var _ecol := PackedColorArray()
var _next_event := 3.0

var _t := 0.0
var _rng := RandomNumberGenerator.new()
var _glow: Node2D
var _quality := -1
var _built := false


func _init() -> void:
	_rng.seed = 4242
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_glow = Node2D.new()
	_glow.name = "Glow"
	_glow.material = U.add_material()
	_glow.draw.connect(_draw_glow)
	add_child(_glow)
	_ep.resize(MAX_AGENTS)
	_ev.resize(MAX_AGENTS)
	_esz.resize(MAX_AGENTS)
	_elife.resize(MAX_AGENTS)
	_emax.resize(MAX_AGENTS)
	_edelay.resize(MAX_AGENTS)
	_eph.resize(MAX_AGENTS)
	_espr.resize(MAX_AGENTS)
	_eflags.resize(MAX_AGENTS)
	_ecol.resize(MAX_AGENTS)
	_elife.fill(0.0)


func _ready() -> void:
	U.ensure_atlas(self)


func configure(p_theme: String, p_area: Rect2) -> void:
	theme_id = p_theme if NEAR.has(p_theme) else "candy"
	area = p_area
	_quality = Tuning.quality
	_cfgs = NEAR[theme_id]
	var total := 0
	var counts: Array = []
	for c in _cfgs:
		var k := maxi(1, int(round(float(c[1]) * U.qmul())))
		counts.append(k)
		total += k
	_n = mini(total, MAX_NEAR)
	_p.resize(_n)
	_v.resize(_n)
	_sz.resize(_n)
	_rot.resize(_n)
	_spin.resize(_n)
	_ph.resize(_n)
	_a.resize(_n)
	_par.resize(_n)
	_cfg.resize(_n)
	_col.resize(_n)
	var i := 0
	for ci in _cfgs.size():
		for j in int(counts[ci]):
			if i >= _n:
				break
			_cfg[i] = ci
			_spawn(i, true)
			i += 1
	_elife.fill(0.0)
	_next_event = _rng.randf_range(2.5, 5.0)
	_built = true


func set_area(p_area: Rect2) -> void:
	if p_area == area:
		return
	var old := area
	area = p_area
	for i in _n:
		var rel := (_p[i] - old.position) / old.size.max(Vector2.ONE)
		_p[i] = area.position + rel * area.size


## World scrolled by dpx px: near elements move faster than the far background (0.3..1.0 of the world).
func apply_scroll(dpx: float) -> void:
	if absf(dpx) > 400.0:
		return
	for i in _n:
		_p[i].y += dpx * _par[i]
	for i in MAX_AGENTS:
		if _elife[i] > 0.0:
			_ep[i].y += dpx * 0.25


func near_count() -> int:
	return _n


func active_agents() -> int:
	var k := 0
	for i in MAX_AGENTS:
		if _elife[i] > 0.0:
			k += 1
	return k


func _side_x(edge: int) -> float:
	var w := area.size.x
	var left := _rng.randf() < 0.5
	var u := _rng.randf_range(-0.04, 0.1) if edge == 1 else _rng.randf_range(0.0, 0.2)
	return area.position.x + (w * u if left else w * (1.0 - u))


func _spawn(i: int, initial: bool) -> void:
	var c: Array = _cfgs[_cfg[i]]
	var z := _rng.randf()
	_sz[i] = lerpf(c[2], c[3], z)
	var cols: Array = c[4]
	_col[i] = Color(String(cols[_rng.randi_range(0, cols.size() - 1)]))
	_a[i] = lerpf(c[5], c[6], z)
	var vy := _rng.randf_range(c[7], c[8])
	_v[i] = Vector2(_rng.randf_range(-8.0, 8.0), vy)
	_par[i] = lerpf(c[9], c[10], z)
	_spin[i] = _rng.randf_range(-float(c[11]), float(c[11]))
	_rot[i] = _rng.randf() * TAU if float(c[11]) > 0.0 else 0.0
	_ph[i] = _rng.randf() * TAU
	var x := _side_x(int(c[15]))
	var y: float
	if initial:
		y = _rng.randf_range(area.position.y, area.end.y)
	elif vy >= 0.0:
		y = area.position.y - _sz[i] * 1.5 - _rng.randf_range(0.0, 120.0)
	else:
		y = area.end.y + _sz[i] * 1.5 + _rng.randf_range(0.0, 120.0)
	_p[i] = Vector2(x, y)


func _process(frame_delta: float) -> void:
	if not _built:
		return
	if Tuning.quality != _quality:
		configure(theme_id, area)
	var delta := minf(frame_delta, 0.05)
	_t += delta
	for i in _n:
		var c: Array = _cfgs[_cfg[i]]
		var p := _p[i] + _v[i] * delta
		p.x += sin(_t * 1.1 + _ph[i]) * float(c[14]) * delta
		_rot[i] += _spin[i] * delta
		var m := _sz[i] * 2.0 + 140.0
		if p.y > area.end.y + m or p.y < area.position.y - m:
			_spawn(i, false)
		else:
			_p[i] = p
	# events
	_next_event -= delta
	if _next_event <= 0.0:
		trigger_event()
	for i in MAX_AGENTS:
		if _elife[i] <= 0.0:
			continue
		if _edelay[i] > 0.0:
			_edelay[i] -= delta
			continue
		_elife[i] -= delta
		var f := _eflags[i]
		var v := _ev[i]
		if f & A_GRAV:
			v.y += 900.0 * delta
			_ev[i] = v
		var p2 := _ep[i] + v * delta
		if f & A_WIGGLE:
			p2.y += sin(_t * 3.0 + _eph[i]) * 14.0 * delta
		if f & A_FLAP_X:
			p2 += Vector2(0.0, sin(_t * 2.3 + _eph[i]) * 50.0 * delta)
		_ep[i] = p2
	queue_redraw()
	_glow.queue_redraw()


## Starts this theme's creature / event now (normally automatic every 6-14 s).
func trigger_event() -> void:
	_next_event = _rng.randf_range(6.0, 14.0) * (1.6 if Tuning.quality <= 0 else 1.0)
	var w := area.size.x
	var h := area.size.y
	var o := area.position
	var right := _rng.randf() < 0.5
	var dirx := -1.0 if right else 1.0
	var sx := o.x + (w + 60.0 if right else -60.0)
	var nmul := U.qmul()
	match String(EVENTS.get(theme_id, "candy")):
		"fish":
			var y0 := o.y + h * _rng.randf_range(0.2, 0.7)
			var spd := _rng.randf_range(130.0, 180.0)
			var n := maxi(3, int(8 * nmul))
			for k in n:
				var off := Vector2(-float(k % 3) * 46.0 - float(k / 3) * 26.0, (float(k % 3) - 1.0) * 34.0 + float(k / 3) * 16.0 - 12.0)
				_agent(B.FISH, Vector2(sx + off.x * dirx - dirx * 20.0, y0 + off.y), Vector2(spd * dirx, 0.0), _rng.randf_range(17.0, 24.0), (w + 300.0) / spd, 0.0, Color("e8fdff", 0.62), A_WIGGLE | A_FLIPX)
		"birds":
			var y1 := o.y + h * _rng.randf_range(0.08, 0.4)
			var spd2 := _rng.randf_range(120.0, 165.0)
			var n2 := maxi(3, int(7 * nmul))
			for k in n2:
				var side := 1.0 if k % 2 == 1 else -1.0
				var rank := float((k + 1) / 2)
				_agent(B.BIRD, Vector2(sx - dirx * rank * 30.0, y1 + side * rank * 20.0), Vector2(spd2 * dirx, -6.0), _rng.randf_range(14.0, 19.0), (w + 360.0) / spd2, 0.0, Color("4a1a3a", 0.62), A_FLAP_Y)
		"comet", "shooting":
			var small := String(EVENTS[theme_id]) == "shooting"
			var p0 := Vector2(o.x + w * (_rng.randf_range(0.6, 1.0) if right else _rng.randf_range(0.0, 0.4)), o.y + h * _rng.randf_range(0.02, 0.25))
			var v0 := Vector2(dirx, _rng.randf_range(0.35, 0.6)).normalized() * (_rng.randf_range(800.0, 1050.0) if small else _rng.randf_range(480.0, 640.0))
			var c0 := Color("c8ffe8") if small else Color("dff2ff")
			_agent(B.TAIL, p0, v0, 70.0 if small else 130.0, 1.4 if small else 2.4, 0.0, c0, A_GLOW | A_ORIENT)
		"butterflies":
			var cols := [Color("ff8ad8"), Color("5ef0ff"), Color("ffe14d")]
			for k in maxi(2, int(3 * nmul)):
				var y2 := o.y + h * _rng.randf_range(0.15, 0.8)
				var spd3 := _rng.randf_range(70.0, 105.0)
				_agent(B.BUTTERFLY, Vector2(sx - dirx * float(k) * 50.0, y2), Vector2(spd3 * dirx, -8.0), _rng.randf_range(15.0, 20.0), (w + 260.0) / spd3, float(k) * 0.4, cols[k % cols.size()], A_FLAP_X)
		"glints":
			var a := Vector2(o.x + w * (0.85 if right else 0.15), o.y + h * _rng.randf_range(0.15, 0.4))
			var dv := Vector2(-dirx * 0.1, 1.0).normalized() * h * 0.08
			for k in maxi(3, int(6 * nmul)):
				_agent(B.SPARKLE, a + dv * float(k) + Vector2(_rng.randf_range(-20, 20), 0), Vector2.ZERO, _rng.randf_range(16.0, 26.0), 0.55, float(k) * 0.09, Color("ffffff"), A_GLOW | A_POP)
		"bubbles":
			var bx := o.x + w * (_rng.randf_range(0.6, 0.9) if right else _rng.randf_range(0.1, 0.4))
			for k in maxi(4, int(9 * nmul)):
				var spd4 := _rng.randf_range(90.0, 150.0)
				_agent(B.BUBBLE, Vector2(bx + _rng.randf_range(-60, 60), o.y + h + 30.0 + _rng.randf_range(0, 120)), Vector2(_rng.randf_range(-15, 15), -spd4), _rng.randf_range(8.0, 22.0), (h + 300.0) / spd4, float(k) * 0.12, Color(1, 1, 1, 0.75), A_WIGGLE)
		"candy":
			var cols2 := [Color("ff6fa8"), Color("ffd23f"), Color("5ab8ff"), Color("a27bff")]
			var cx := o.x + w * (_rng.randf_range(0.65, 0.9) if right else _rng.randf_range(0.1, 0.35))
			for k in maxi(3, int(5 * nmul)):
				var spd5 := _rng.randf_range(80.0, 120.0)
				_agent(B.STAR if k % 2 == 0 else B.HEART, Vector2(cx + _rng.randf_range(-50, 50), o.y + h + 40.0 + float(k) * 50.0), Vector2(_rng.randf_range(-12, 12), -spd5), _rng.randf_range(11.0, 16.0), (h + 400.0) / spd5, 0.0, Color(cols2[k % cols2.size()], 0.7), A_WIGGLE)
		"laser":
			var y3 := o.y + h * _rng.randf_range(0.08, 0.45)
			for k in 2:
				var c3 := Color("22e4ff") if k == 0 else Color("ff3fd1")
				_agent(B.TAIL, Vector2(sx - dirx * 120.0, y3 + float(k) * 16.0), Vector2(dirx * 1500.0, 0.0), 150.0, (w + 400.0) / 1500.0, float(k) * 0.08, c3, A_GLOW | A_ORIENT)
		"fireballs":
			for k in maxi(2, int(4 * nmul)):
				var lft := _rng.randf() < 0.5
				var p4 := Vector2(o.x + w * (_rng.randf_range(0.0, 0.22) if lft else _rng.randf_range(0.78, 1.0)), o.y + h + 20.0)
				var v4 := Vector2(_rng.randf_range(60.0, 160.0) * (1.0 if lft else -1.0), -_rng.randf_range(700.0, 950.0))
				_agent(B.TAIL, p4, v4, 46.0, 2.2, float(k) * 0.25, Color("ffb02e"), A_GLOW | A_ORIENT | A_GRAV)


func _agent(spr: int, p: Vector2, v: Vector2, sz: float, life: float, delay: float, c: Color, flags: int) -> void:
	for i in MAX_AGENTS:
		if _elife[i] <= 0.0:
			_ep[i] = p
			_ev[i] = v
			_esz[i] = sz
			_elife[i] = life
			_emax[i] = life
			_edelay[i] = delay
			_eph[i] = _rng.randf() * TAU
			_espr[i] = spr
			_ecol[i] = c
			_eflags[i] = flags
			return


func _near_alpha(i: int) -> float:
	# keep the centre column calm: fade near elements that drift inward
	var cx := area.position.x + area.size.x * 0.5
	var f := smoothstep(area.size.x * 0.14, area.size.x * 0.34, absf(_p[i].x - cx))
	return _a[i] * lerpf(0.3, 1.0, f)


func _draw() -> void:
	var tex := U.atlas()
	if not _built or tex == null:
		return
	var pk := 1.0 + 0.1 * pulse
	for i in _n:
		var c: Array = _cfgs[_cfg[i]]
		if bool(c[12]):
			continue
		var col := _col[i]
		col.a = _near_alpha(i)
		var hs := _sz[i] * pk
		var spr: int = c[0]
		if spr == B.LEAF:
			var flip := 0.35 + 0.65 * absf(sin(_t * 1.5 + _ph[i]))
			U.spr_xf(self, tex, spr, _p[i], _rot[i] + sin(_t * 1.2 + _ph[i]) * 0.5, hs, hs * flip, col)
		elif spr == B.SMOKE:
			U.spr_xf(self, tex, spr, _p[i], _rot[i], hs * (1.0 + 0.1 * sin(_t + _ph[i])), hs, col)
		else:
			U.spr_xf(self, tex, spr, _p[i], _rot[i], hs, hs * float(c[13]), col)
	for i in MAX_AGENTS:
		if _elife[i] <= 0.0 or _edelay[i] > 0.0 or (_eflags[i] & A_GLOW):
			continue
		_draw_agent(self, tex, i)


func _draw_glow() -> void:
	var tex := U.atlas()
	if not _built or tex == null:
		return
	var pk := 1.0 + 0.15 * pulse
	var halos := Tuning.quality > 0
	for i in _n:
		var c: Array = _cfgs[_cfg[i]]
		if not bool(c[12]):
			continue
		var col := _col[i]
		var spr: int = c[0]
		var a := _near_alpha(i)
		if spr == B.SPARKLE or spr == B.DIAMOND:
			# twinkling glints
			a *= pow(0.5 + 0.5 * sin(_t * (1.3 + 0.4 * _par[i]) + _ph[i]), 3.0)
		col.a = a
		var hs := _sz[i] * pk
		if spr == B.STREAK:
			U.spr_xf(_glow, tex, spr, _p[i], PI * 0.5, hs, maxf(hs * float(c[13]), 3.0), col)
			if halos:
				U.spr_xf(_glow, tex, B.GLOW, _p[i], PI * 0.5, hs * 0.9, 16.0, Color(col, a * 0.25))
		elif spr == B.DISC:
			if halos:
				U.spr(_glow, tex, B.GLOW, _p[i], hs * 6.0, Color(col, a * 0.45))
			var v := _v[i]
			U.spr_xf(_glow, tex, B.STREAK, _p[i] - v.normalized() * hs * 1.6, v.angle(), hs * 2.6, hs * 1.1, Color(col, a * 0.8))
			U.spr(_glow, tex, B.DISC, _p[i], hs * 0.7, Color(1.0, 0.94, 0.75, a))
		else:
			U.spr_xf(_glow, tex, spr, _p[i], _rot[i], hs, hs * float(c[13]), col)
			if halos and spr != B.SOFT:
				U.spr(_glow, tex, B.GLOW, _p[i], hs * 2.2, Color(col, a * 0.3))
	for i in MAX_AGENTS:
		if _elife[i] <= 0.0 or _edelay[i] > 0.0 or not (_eflags[i] & A_GLOW):
			continue
		_draw_agent(_glow, tex, i)


func _draw_agent(ci: CanvasItem, tex: Texture2D, i: int) -> void:
	var f := _eflags[i]
	var p := _ep[i]
	var v := _ev[i]
	var sz := _esz[i]
	var c := _ecol[i]
	var k := 1.0 - _elife[i] / maxf(_emax[i], 0.001)
	# fade in/out at the ends of the life
	var a := smoothstep(0.0, 0.08, k) * (1.0 - smoothstep(0.85, 1.0, k))
	var spr := _espr[i]
	if f & A_POP:
		var g := U.ease_out_back(k / 0.3, 2.8)
		var s := sz * g * (1.0 - smoothstep(0.55, 1.0, k))
		c.a *= a
		U.spr_xf(ci, tex, B.SPARKLE, p, k * 1.5, s, s, c)
		U.spr_xf(ci, tex, B.DIAMOND, p, 0.0, s * 0.3, s * 0.3, c)
		if Tuning.quality > 0:
			U.spr(ci, tex, B.GLOW, p, s * 1.8, Color(0.8, 0.95, 1.0, c.a * 0.5))
		return
	c.a *= a
	if f & A_ORIENT:
		var ang := v.angle()
		var len := sz
		var head := p
		U.spr_xf(ci, tex, B.TAIL, head - v.normalized() * len * 0.78, ang, len, len * 0.09 + 3.0, c)
		if Tuning.quality > 0:
			U.spr(ci, tex, B.GLOW, head, len * 0.22 + 10.0, Color(c, c.a * 0.7))
		return
	var hx := sz
	var hy := sz
	if f & A_FLAP_Y:
		hy = sz * sin(_t * 9.0 + _eph[i])
	if f & A_FLAP_X:
		hx = sz * (0.25 + 0.75 * absf(sin(_t * 13.0 + _eph[i])))
	if (f & A_FLIPX) or (f & A_WIGGLE and spr == B.FISH):
		if v.x < 0.0:
			hx = -hx
	var rot := 0.0
	if f & A_WIGGLE and spr == B.FISH:
		rot = sin(_t * 6.0 + _eph[i]) * 0.08
	elif spr == B.STAR or spr == B.HEART:
		rot = sin(_t * 1.6 + _eph[i]) * 0.3
	U.spr_xf(ci, tex, spr, p, rot, hx, hy, c)
