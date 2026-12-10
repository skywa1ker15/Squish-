extends "res://scripts/world/obstacles/obstacle_base.gd"
## Adventure boss (level 10 of every world). A screen-anchored entity like the chaser: the generator calls
## anchor(top_local, view_h) every frame, so local coordinates == screen coordinates.
##
## Fight loop: enter (descends + roar) -> [attack x N -> open] ... ; HP thresholds switch phases 1 -> 2 -> 3
## (roar, flash, attacks get faster / denser / new types) ; HP 0 -> defeat sequence -> is_done().
## Every attack is telegraphed (warning dashes / markers / glowing mouth) for TEL s before it can hurt, and
## every row of the screen keeps a free interval >= Tuning.MIN_GAP at all times (tests/test_adventure.gd).
##   lanes  - k of 4 screen columns are slammed for ACTIVE s (never all; phase 3: two volleys)
##   drops  - balls fall from markers at the top, >= 260 px apart (themed: gumdrops, seeds, meteors...)
##   wave   - a horizontal bar with a 230 px gap sweeps down the screen (phase 3: two bars)
##   radial - a fan of orbs from the mouth with a 3-slot gap
## Damage: (1) power cores dropped while the weak point is open: touch one and it zips into the boss (1 dmg);
## (2) dash / fever smash into the open weak point (2 dmg, closes it). The body and weak point are solids
## (bouncy jelly), never hazards. The boss is `breakable` so the game's dash/fever smash code reaches smash().
## params: world ("w1".."w6"), hp (default 12), name.

signal damaged(amount: int, pos: Vector2, hp_left: int)
signal phase_changed(phase: int)
signal attack_started(id: String)
signal core_spawned(pos: Vector2)
signal defeated(pos: Vector2)

const BossArt := preload("res://scripts/world/boss_art.gd")

const BODY_Y := 450.0
const BODY_R := 112.0
const WEAK_R := 34.0
const TOP_Y := 150.0             ## attacks start here (above the blob's TOP_MARGIN limit)
const LANE_N := 4
const ACTIVE := 0.55
const ORB_R := 30.0
const RADIAL_R := 22.0
const RADIAL_D0 := 150.0         ## orbs burst out at the body's edge (closer in they would pinch the side rows)
const WAVE_TH := 38.0
const WAVE_GAP := 236.0
const WAVE_Y0 := 650.0           ## bars start below the boss (its body would block the gap higher up)
const CORE_R := 26.0
const ENTER_TIME := 2.4
const PHASE_TIME := 1.9
const DEFEAT_TIME := 2.6
const OPEN_TIME := [3.8, 3.4, 3.0]
const REST_TIME := [1.15, 0.9, 0.65]
const TEL := [1.0, 0.85, 0.72]
const ATTACKS_PER_CYCLE := [2, 2, 3]
const CORES := [2, 2, 3]
## attack sets per world and phase
const SETS := {
	"w1": [["lanes", "drops"], ["lanes", "drops", "wave"], ["lanes", "wave", "drops"]],
	"w2": [["lanes", "wave"], ["lanes", "wave", "radial"], ["wave", "radial", "lanes"]],
	"w3": [["drops", "lanes"], ["drops", "lanes", "radial"], ["radial", "drops", "lanes"]],
	"w4": [["wave", "lanes"], ["wave", "lanes", "radial"], ["radial", "wave", "lanes"]],
	"w5": [["drops", "lanes"], ["drops", "lanes", "wave"], ["wave", "drops", "lanes"]],
	"w6": [["radial", "wave"], ["radial", "wave", "lanes"], ["radial", "wave", "lanes", "drops"]],
}
const NAMES := {"w1": "King Gummy", "w2": "Kraken Queen", "w3": "Chompzilla", "w4": "DJ Prism",
	"w5": "Magma Golem", "w6": "Void Eye"}

var world := "w1"
var boss_name := "Boss"
var max_hp := 12
var hp := 12
var phase := 1
var state := "enter"             ## enter | idle | attack | open | phase | defeat | gone
var view_h := 1280.0
var cores: Array = []            ## {p, v, t, life, fly(bool), ft, from}
var weak_open := false

var _st := 0.0                   ## time in state
var _atk: Dictionary = {}
var _atk_count := 0
var _set_i := 0
var _hurt := 0.0
var _look := Vector2.DOWN
var _enter_y := -620.0
var _rng := RandomNumberGenerator.new()
var _defeat_emitted := false
var _last_lanes: Array = []
var _shake := 0.0
var _cols: Array = []
var _style_hz := Color.RED


func _build() -> void:
	world = str(params.get("world", "w1"))
	if not SETS.has(world):
		world = "w1"
	boss_name = str(params.get("name", NAMES.get(world, "Boss")))
	max_hp = maxi(3, int(params.get("hp", 12)))
	hp = max_hp
	phase = 1
	state = "enter"
	display_name = boss_name
	hazard_kind = true
	breakable = true
	height = 4000.0                  # never recycled by distance; the generator removes it when is_done()
	pivot = Vector2(W * 0.5, BODY_Y)
	squish_axes = Vector2(1, 1)
	breathe = 0.018
	lean_amt = 8.0
	dyn = true
	cores.clear()
	weak_open = false
	_st = 0.0
	_atk = {}
	_atk_count = 0
	_set_i = 0
	_hurt = 0.0
	_shake = 0.0
	_defeat_emitted = false
	_last_lanes = []
	_rng.seed = rseed
	_cols = BossArt.palette(world)
	_style_hz = Art.hazard(style)
	var key := ["boss", world, Art.sid(style), Tuning.quality]
	set_mesh(Art.cached(key, func(m: RefCounted) -> void:
		var tmp := MK.new()
		BossArt.build(tmp, world, BODY_R, style)
		m.append(tmp, Transform2D(0.0, Vector2(W * 0.5, BODY_Y)))))
	_apply_vis_transform()


# ============================================================================================ public API

## Generator: glue to the top of the screen (local y of the screen top) and learn the view height.
func anchor(top_local: float, p_view_h: float = 1280.0) -> void:
	position.y = top_local
	view_h = maxf(p_view_h, 900.0)


func is_done() -> bool:
	return state == "gone"


func is_defeated() -> bool:
	return state == "defeat" or state == "gone"


func is_vulnerable() -> bool:
	return state == "idle" or state == "attack" or state == "open"


func hp01() -> float:
	return clampf(float(hp) / float(max_hp), 0.0, 1.0)


## Screen position of the weak point.
func weak_point() -> Vector2:
	return g(_body_c() + Vector2(0, BODY_R + 22.0))


func body_center() -> Vector2:
	return g(_body_c())


## Apply damage (cores / smashes / tests). Returns true if it counted.
func hit(amount: int, at: Vector2 = Vector2.INF) -> bool:
	if not is_vulnerable() or amount <= 0:
		return false
	var pos := at if at != Vector2.INF else body_center()
	hp = maxi(0, hp - amount)
	_hurt = 1.0
	_shake = 0.35
	bump(pos, 1.4)
	damaged.emit(amount, pos, hp)
	if hp <= 0:
		_enter("defeat")
		_atk = {}
		weak_open = false
		cores.clear()
	else:
		var np := _phase_for(hp)
		if np > phase:
			phase = np
			_enter("phase")
			_atk = {}
			weak_open = false
			phase_changed.emit(phase)
	return true


## Fever / dash smash at screen point p: only the OPEN weak point breaks (2 damage, then it shuts).
func smash(p: Vector2) -> bool:
	if not weak_open or not is_vulnerable():
		return false
	if p.distance_to(weak_point()) > WEAK_R + 46.0:
		return false
	weak_open = false
	_spawn_debris(to_local(p))
	_smash_t = 0.0
	hit(2, p)
	if state == "open":
		_enter("idle")
	return true


func get_smash_color() -> Color:
	return _cols[3] if _cols.size() > 3 else Color.WHITE


## Skip to the attack loop (tests / profiler).
func skip_intro() -> void:
	if state == "enter":
		_enter("idle")


## Test hook: force an attack now.
func force_attack(id: String) -> void:
	_start_attack(id)


func current_attack() -> String:
	return str(_atk.get("type", "")) if state == "attack" else ""


# ============================================================================================ logic

func _phase_for(h: int) -> int:
	var lost := float(max_hp - h) / float(max_hp)
	if lost >= 2.0 / 3.0 - 0.001:
		return 3
	if lost >= 1.0 / 3.0 - 0.001:
		return 2
	return 1


func _enter(s: String) -> void:
	state = s
	_st = 0.0
	if s == "open":
		weak_open = true
		var n: int = CORES[phase - 1]
		for i in n:
			_spawn_core(i, n)
	elif s != "attack":
		weak_open = false


func _on_tick(dt: float) -> void:
	_st += dt
	_hurt = maxf(0.0, _hurt - dt * 3.0)
	_shake = maxf(0.0, _shake - dt)
	match state:
		"enter":
			if _st >= ENTER_TIME:
				_enter("idle")
			elif _st - dt < 1.3 and _st >= 1.3:
				attack_started.emit("roar")
		"idle":
			if _st >= REST_TIME[phase - 1]:
				if _atk_count >= ATTACKS_PER_CYCLE[phase - 1]:
					_atk_count = 0
					_enter("open")
				else:
					_start_attack(_next_attack())
		"attack":
			_atk.t = float(_atk.t) + dt
			if float(_atk.t) >= float(_atk.dur):
				_atk = {}
				_atk_count += 1
				_enter("idle")
		"open":
			if _st >= OPEN_TIME[phase - 1]:
				_enter("idle")
		"phase":
			if _st - dt < 0.25 and _st >= 0.25:
				attack_started.emit("roar")
			if _st >= PHASE_TIME:
				_atk_count = 0
				_set_i = 0
				_enter("idle")
		"defeat":
			_shake = 0.6
			if _st >= DEFEAT_TIME and not _defeat_emitted:
				_defeat_emitted = true
				_spawn_debris(_body_c())
				_smash_t = 0.0
				defeated.emit(body_center())
			if _st >= DEFEAT_TIME + 1.0:
				state = "gone"
	_tick_cores(dt)


func _next_attack() -> String:
	var set_: Array = SETS[world][phase - 1]
	var id: String = set_[_set_i % set_.size()]
	_set_i += 1
	return id


func _start_attack(id: String) -> void:
	var tel: float = TEL[phase - 1]
	_atk = {"type": id, "t": 0.0, "tel": tel}
	state = "attack"
	_st = 0.0
	weak_open = false
	match id:
		"lanes":
			var volleys := 2 if phase == 3 else 1
			var k := 1 if phase == 1 else 2
			var vs: Array = []
			var prev: Array = _last_lanes
			for v in volleys:
				var lanes := _pick_lanes(k, prev)
				vs.append({"lanes": lanes, "start": float(v) * (tel + ACTIVE + 0.15)})
				prev = lanes
			_last_lanes = prev
			_atk["volleys"] = vs
			_atk["dur"] = float(volleys - 1) * (tel + ACTIVE + 0.15) + tel + ACTIVE + 0.2
		"drops":
			var slots := [90.0, 270.0, 450.0, 630.0]
			var waves: int = [3, 3, 4][phase - 1]
			var step: float = [0.6, 0.5, 0.42][phase - 1]
			var orbs: Array = []
			for wv in waves:
				# two balls on non-adjacent slots (>= 360 px apart) or one ball
				# pairs (0,2) / (1,3) only: the outer pair (0,3) + the body would pinch both side gaps
				var a := _rng.randi_range(0, 3)
				var b := (a + 2) % 4
				var start := float(wv) * step
				orbs.append({"x": slots[a], "start": start})
				if phase >= 2 or wv % 2 == 1:
					orbs.append({"x": slots[b], "start": start})
			_atk["orbs"] = orbs
			_atk["dur"] = float(waves - 1) * step + tel + _fall_time() + 0.2
		"wave":
			var n := 2 if phase == 3 else 1
			var bars: Array = []
			var last_gx := -1000.0
			for i in n:
				var gx := _rng.randf_range(WAVE_GAP * 0.5 + 20.0, W - WAVE_GAP * 0.5 - 20.0)
				if absf(gx - last_gx) < 200.0:
					gx = W - gx
				last_gx = gx
				bars.append({"gx": gx, "start": float(i) * 1.15})
			_atk["bars"] = bars
			_atk["speed"] = [300.0, 350.0, 400.0][phase - 1]
			_atk["dur"] = float(n - 1) * 1.15 + tel + (view_h + 80.0 - WAVE_Y0) / float(_atk.speed) + 0.1
		"radial":
			var cnt: int = [9, 11, 11][phase - 1]
			var gap := _rng.randi_range(2, cnt - 5)
			var angs: Array = []
			for i in cnt:
				if i >= gap and i < gap + 3:
					continue
				angs.append(lerpf(deg_to_rad(30.0), deg_to_rad(150.0), float(i) / float(cnt - 1)))
			_atk["angs"] = angs
			_atk["speed"] = [250.0, 280.0, 310.0][phase - 1]
			_atk["dur"] = tel + (1500.0 - RADIAL_D0) / float(_atk.speed)
		_:
			_atk["dur"] = 0.5
	attack_started.emit(id)


func _pick_lanes(k: int, avoid: Array) -> Array:
	var all := [0, 1, 2, 3]
	var out: Array = []
	var tries := 0
	while out.size() < k and tries < 30:
		tries += 1
		var i: int = all[_rng.randi_range(0, 3)]
		if out.has(i):
			continue
		if tries < 12 and avoid.has(i):
			continue
		# the two outer lanes + the body in the middle would leave no gap >= MIN_GAP on the body's rows
		if (i == 0 and out.has(3)) or (i == 3 and out.has(0)):
			continue
		out.append(i)
	return out


func _fall_time() -> float:
	# y = TOP_Y + 260 t + 520 t^2 reaches view_h + 60
	var d := view_h + 60.0 - TOP_Y
	return (-260.0 + sqrt(260.0 * 260.0 + 4.0 * 520.0 * d)) / (2.0 * 520.0)


func _lane_rect(i: int) -> Rect2:
	var lw := W / float(LANE_N)
	return Rect2(lw * float(i) + 12.0, TOP_Y, lw - 24.0, view_h - TOP_Y + 40.0)


## Volley state: [phase(0 wait,1 tel,2 active,3 done), f]
func _volley_state(v: Dictionary) -> Array:
	var tt := float(_atk.t) - float(v.start)
	var tel := float(_atk.tel)
	if tt < 0.0:
		return [0, 0.0]
	if tt < tel:
		return [1, tt / tel]
	if tt < tel + ACTIVE:
		return [2, (tt - tel) / ACTIVE]
	return [3, 1.0]


func _orb_y(o: Dictionary) -> float:
	var tt := float(_atk.t) - float(o.start) - float(_atk.tel)
	if tt < 0.0:
		return -INF
	return TOP_Y + 260.0 * tt + 520.0 * tt * tt


func _bar_y(b: Dictionary) -> float:
	var tt := float(_atk.t) - float(b.start) - float(_atk.tel)
	if tt < 0.0:
		return -INF
	return WAVE_Y0 + float(_atk.speed) * tt


func _radial_d() -> float:
	var tt := float(_atk.t) - float(_atk.tel)
	return -INF if tt < 0.0 else RADIAL_D0 + float(_atk.speed) * tt


func _mouth() -> Vector2:
	return _body_c() + Vector2(0, BODY_R * 0.45)


func _body_c() -> Vector2:
	var c := Vector2(W * 0.5, BODY_Y)
	if state == "enter":
		c.y = lerpf(_enter_y, BODY_Y, ease(clampf(_st / (ENTER_TIME * 0.6), 0.0, 1.0), 0.35))
	elif state == "gone":
		c.y = BODY_Y
	c.y += sin(t * 1.7) * 8.0
	c.x += sin(t * 0.9) * 14.0
	if _shake > 0.0:
		c += Vector2(sin(t * 61.0), cos(t * 53.0)) * 9.0 * minf(_shake * 2.0, 1.0)
	return c


# --- power cores -------------------------------------------------------------------------------------

func _spawn_core(i: int, n: int) -> void:
	var from := _body_c() + Vector2(0, BODY_R + 22.0)
	var tx := lerpf(150.0, W - 150.0, (float(i) + 0.5) / float(n)) + _rng.randf_range(-50.0, 50.0)
	var ty := _rng.randf_range(view_h * 0.55, view_h * 0.72)
	cores.append({"p": from, "target": Vector2(tx, ty), "t": 0.0, "life": OPEN_TIME[phase - 1] + 3.0,
		"fly": false, "ft": 0.0, "from": from})
	core_spawned.emit(g(from))


func _tick_cores(dt: float) -> void:
	var i := cores.size() - 1
	while i >= 0:
		if i >= cores.size():
			i = cores.size() - 1
			continue
		var c: Dictionary = cores[i]
		c.t = float(c.t) + dt
		if bool(c.fly):
			c.ft = float(c.ft) + dt
			var f := clampf(float(c.ft) / 0.42, 0.0, 1.0)
			var dst := _body_c() + Vector2(0, BODY_R * 0.2)
			var ctrl := (Vector2(c.from) + dst) * 0.5 + Vector2(0, -160.0)
			c.p = Vector2(c.from).lerp(ctrl, f).lerp(ctrl.lerp(dst, f), f)
			if f >= 1.0:
				cores.remove_at(i)
				hit(1, g(dst))
		else:
			# ease from the weak point to its hover spot, then bob there
			var k := clampf(float(c.t) / 0.9, 0.0, 1.0)
			var e := 1.0 - pow(1.0 - k, 3.0)
			var tg: Vector2 = c.target
			c.p = Vector2(c.from).lerp(tg, e) + Vector2(sin(float(c.t) * 2.3 + float(i)) * 10.0, sin(float(c.t) * 3.1) * 8.0) * k
			if float(c.t) >= float(c.life) or not is_vulnerable():
				cores.remove_at(i)
		i -= 1


func collect_core(i: int) -> void:
	if i < 0 or i >= cores.size():
		return
	var c: Dictionary = cores[i]
	if bool(c.fly):
		return
	c.fly = true
	c.ft = 0.0
	c.from = c.p


func observe_blobs(blobs: Array) -> void:
	super.observe_blobs(blobs)
	var best := INF
	var c := body_center()
	for b in blobs:
		if b == null or not is_instance_valid(b) or b.dead:
			continue
		var bc: Vector2 = b.center
		var d := bc - c
		if d.length() < best:
			best = d.length()
			_look = d / maxf(1.0, d.length())
		for i in cores.size():
			var core: Dictionary = cores[i]
			if not bool(core.fly) and float(core.t) > 0.5 and g(core.p).distance_to(bc) < float(b.radius) + CORE_R:
				collect_core(i)


## Test helper (no Blob node needed): collect the core i as if touched.
func debug_collect_all() -> void:
	for i in cores.size():
		collect_core(i)


# ============================================================================================ collision

func _on_register(cw: CollisionWorld) -> void:
	if state == "gone":
		return
	var bc := _body_c()
	if state != "defeat" or _st < DEFEAT_TIME:
		cw.add_solid(Geo.circle(g(bc), BODY_R * 0.9), self, 0.6, vel())
		if weak_open:   # closed, the plate is armour art only (a solid there would pinch the radial fan's rows)
			cw.add_solid(Geo.circle(g(bc + Vector2(0, BODY_R + 22.0)), WEAK_R), self, 0.6, vel())
	if state != "attack":
		return
	match str(_atk.type):
		"lanes":
			for v in _atk.volleys:
				if int(_volley_state(v)[0]) == 2:
					for li in v.lanes:
						var r := _lane_rect(int(li))
						cw.add_hazard(Geo.poly(_gpts(r)), self)
		"drops":
			for o in _atk.orbs:
				var y := _orb_y(o)
				if y > -INF and y < view_h + 60.0:
					cw.add_hazard(Geo.circle(g(Vector2(float(o.x), y)), ORB_R), self)
		"wave":
			for b in _atk.bars:
				var y2 := _bar_y(b)
				if y2 > -INF and y2 < view_h + 60.0:
					var gx: float = b.gx
					var l := Rect2(-40.0, y2 - WAVE_TH * 0.5, gx - WAVE_GAP * 0.5 + 40.0, WAVE_TH)
					var rr := Rect2(gx + WAVE_GAP * 0.5, y2 - WAVE_TH * 0.5, W + 40.0 - (gx + WAVE_GAP * 0.5), WAVE_TH)
					cw.add_hazard(Geo.poly(_gpts(l)), self)
					cw.add_hazard(Geo.poly(_gpts(rr)), self)
		"radial":
			var d := _radial_d()
			if d > -INF:
				var m := _mouth()
				for a in _atk.angs:
					var p := m + Vector2(cos(float(a)), sin(float(a))) * d
					if p.y < view_h + 60.0 and p.x > -60.0 and p.x < W + 60.0:
						cw.add_hazard(Geo.circle(g(p), RADIAL_R), self)


func _gpts(r: Rect2) -> PackedVector2Array:
	var xf := get_global_transform()
	return xf * PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])


func get_local_bounds() -> Rect2:
	return Rect2(0, 0, W, view_h)


# ============================================================================================ visuals

func _animate(_dt: float) -> void:
	vis_shift = _body_c() - Vector2(W * 0.5, BODY_Y)
	_apply_vis_transform()
	var flash := _hurt
	if state == "defeat":
		flash = maxf(flash, 0.5 + 0.5 * sin(_st * 26.0))
		if _st >= DEFEAT_TIME:
			vis.visible = false
	elif state == "gone":
		vis.visible = false
	else:
		vis.visible = true
	vis.modulate = Color(1.0 + flash * 1.2, 1.0 + flash * 0.6, 1.0 + flash * 0.6, 1.0)


func tick(dt: float) -> void:
	super.tick(dt)
	if _smash_t >= 0.0 and not smashed:
		_smash_t += dt
		_update_debris(dt)
		if state != "gone" and not (state == "defeat" and _st >= DEFEAT_TIME):
			vis.modulate.a = 1.0
			vis.visible = true
		fxp.queue_redraw()
		if _smash_t > DEBRIS_TIME:
			_smash_t = -1.0


func _hz() -> Color:
	return _style_hz


func _paint_dyn(m: RefCounted) -> void:
	if state == "gone":
		return
	var bc := _body_c()
	if state != "defeat" or _st < DEFEAT_TIME:
		_paint_weak(m, bc)
		_paint_face(m, bc)
	if state == "attack":
		match str(_atk.type):
			"lanes":
				_paint_lanes(m)
			"drops":
				_paint_drops(m)
			"wave":
				_paint_wave(m)
			"radial":
				_paint_radial(m)
	_paint_cores(m)
	if state == "phase" or (state == "enter" and _st > 1.3 and _st < 2.2):
		var k := clampf(_st / PHASE_TIME, 0.0, 1.0) if state == "phase" else (_st - 1.3) / 0.9
		var c: Color = _cols[3]
		for i in 3:
			var f := fposmod(k * 2.0 + float(i) / 3.0, 1.0)
			m.ring(bc, BODY_R * (1.0 + f * 2.2), BODY_R * (1.06 + f * 2.2), Art.a(c, 0.0), Art.a(c.lightened(0.3), 0.55 * (1.0 - f)), 36)
	if state == "defeat":
		var k2 := clampf(_st / DEFEAT_TIME, 0.0, 1.0)
		if _st < DEFEAT_TIME:
			for i in 5:
				var ang := float(i) * 2.4 + _st * 3.0
				var p := bc + Vector2(cos(ang), sin(ang)) * BODY_R * (0.4 + 0.5 * fposmod(_st * 1.7 + float(i) * 0.37, 1.0))
				m.sparkle(p, 14.0 + 10.0 * k2, Art.a(Color.WHITE, 0.9), ang)
		else:
			var f2 := clampf((_st - DEFEAT_TIME) / 0.8, 0.0, 1.0)
			var c2: Color = _cols[3]
			m.fan(bc, BODY_R * (1.0 + 3.0 * f2), Art.a(Color.WHITE, 0.8 * (1.0 - f2)), Art.a(c2, 0.0), 32)


func _paint_face(m: RefCounted, bc: Vector2) -> void:
	var angry := state == "attack" or state == "phase" or (state == "enter" and _st > 1.2)
	var tel_k := 0.0
	if state == "attack" and float(_atk.t) < float(_atk.tel):
		tel_k = float(_atk.t) / float(_atk.tel)
	var lid := 0.55 if angry else 0.1
	if state == "defeat":
		lid = 0.0
	var hurt_look := _look if _hurt <= 0.0 else Vector2(sin(t * 40.0), 0.3)
	match world:
		"w6":
			# the single giant eye
			var ec := bc + Vector2(0, -6)
			var er := BODY_R * 0.52
			m.circle(ec, er * 1.06, Color(0.05, 0.0, 0.1), 28)
			m.circle(ec, er, Color(0.97, 0.95, 1.0), 28)
			var pp := ec + hurt_look.limit_length(1.0) * er * 0.4
			m.circle(pp, er * 0.55, Color("a24dff").lerp(_hz(), tel_k), 24)
			m.circle(pp, er * 0.28, Color(0.05, 0.0, 0.08), 18)
			m.circle(pp + Vector2(-er * 0.18, -er * 0.2), er * 0.12, Color(1, 1, 1, 0.9), 10)
			if lid > 0.2:
				var y := ec.y - er + er * 2.0 * lid * 0.5
				m.rect(Rect2(ec.x - er - 2.0, ec.y - er - 2.0, er * 2.0 + 4.0, y - (ec.y - er) + 2.0), Color("2a1660"))
				m.seg(Vector2(ec.x - er, y), Vector2(ec.x + er, y), Color("c9a8ff"), 3.0)
			if state == "defeat":
				m.seg(ec + Vector2(-er * 0.5, -er * 0.5), ec + Vector2(er * 0.5, er * 0.5), Color(0.1, 0.0, 0.1), 8.0)
				m.seg(ec + Vector2(er * 0.5, -er * 0.5), ec + Vector2(-er * 0.5, er * 0.5), Color(0.1, 0.0, 0.1), 8.0)
			return
		"w4":
			# shades
			var sy := bc.y - BODY_R * 0.18
			var shade := Rect2(bc.x - BODY_R * 0.78, sy - 22.0, BODY_R * 1.56, 46.0)
			m.convex(Art.rrect(shade, 18.0, 4), Color(0.03, 0.02, 0.08))
			m.seg(Vector2(shade.position.x + 14, sy - 10), Vector2(shade.position.x + 60, sy - 10), Art.a(Color("22e4ff"), 0.9), 4.0)
			m.seg(Vector2(shade.end.x - 70, sy - 10), Vector2(shade.end.x - 24, sy - 10), Art.a(Color("ff3fd1"), 0.9), 4.0)
			if angry:
				for sx: float in [-1.0, 1.0]:
					m.circle(Vector2(bc.x + sx * BODY_R * 0.4, sy + 4.0), 8.0, Art.a(_hz(), 0.9), 10)
		_:
			for sx: float in [-1.0, 1.0]:
				var ep := bc + Vector2(sx * BODY_R * 0.38, -BODY_R * 0.16)
				var er2 := BODY_R * 0.2
				if state == "defeat":
					m.seg(ep + Vector2(-er2 * 0.6, -er2 * 0.6), ep + Vector2(er2 * 0.6, er2 * 0.6), Color(0.15, 0.04, 0.1), 6.0)
					m.seg(ep + Vector2(er2 * 0.6, -er2 * 0.6), ep + Vector2(-er2 * 0.6, er2 * 0.6), Color(0.15, 0.04, 0.1), 6.0)
				else:
					Art.eye(m, ep, er2, hurt_look, lid, Color(0.12, 0.04, 0.1).lerp(Color(0.85, 0.05, 0.1), tel_k))
					if angry:
						m.seg(ep + Vector2(-sx * er2 * 1.1, -er2 * 1.35), ep + Vector2(sx * er2 * 0.9, -er2 * 0.95), Color(0.15, 0.04, 0.1), 7.0)
	# mouth
	var mc := bc + Vector2(0, BODY_R * 0.36)
	var open_k := tel_k if state == "attack" else (0.6 if state == "phase" or (state == "enter" and _st > 1.2) else 0.0)
	if state == "attack" and float(_atk.t) >= float(_atk.tel):
		open_k = 0.8
	if _hurt > 0.0:
		open_k = maxf(open_k, 0.5)
	if open_k > 0.05:
		var mo := Art.ellipse_pts(mc, BODY_R * (0.28 + 0.1 * open_k), BODY_R * 0.06 + BODY_R * 0.2 * open_k, 0.0, 20)
		m.convex(mo, Color(0.16, 0.02, 0.08))
		m.convex(Art.ellipse_pts(mc + Vector2(0, BODY_R * 0.1 * open_k), BODY_R * 0.16, BODY_R * 0.07 * open_k, 0.0, 12), Color("ff6f91"))
		for i in 4:
			var tx := mc.x + lerpf(-BODY_R * 0.22, BODY_R * 0.22, float(i) / 3.0)
			var ty := mc.y - BODY_R * 0.05 - BODY_R * 0.2 * open_k * 0.8
			m.tri(Vector2(tx - 7, ty), Vector2(tx + 7, ty), Vector2(tx, ty + 12), Color(1, 1, 0.95))
	elif state == "defeat":
		m.arc(mc + Vector2(0, 16), BODY_R * 0.2, PI * 1.15, PI * 1.85, Color(0.15, 0.04, 0.1), 6.0, 10)
	else:
		m.arc(mc - Vector2(0, 10), BODY_R * 0.22, 0.25, PI - 0.25, Color(0.15, 0.04, 0.1), 6.0, 12)


func _paint_weak(m: RefCounted, bc: Vector2) -> void:
	var wp := bc + Vector2(0, BODY_R + 22.0)
	var acc: Color = _cols[3]
	if weak_open:
		var k := Art.pulse(t, 7.0)
		m.fan(wp, WEAK_R * 2.6, Art.a(acc.lightened(0.3), 0.5 + 0.2 * k), Art.a(acc, 0.0), 24)
		m.circle(wp, WEAK_R, acc.lightened(0.15), 24)
		m.circle(wp, WEAK_R * 0.6, Color(1, 1, 0.92), 18)
		m.line(Art.circle_pts(wp, WEAK_R, 24), acc.darkened(0.4), 3.0, true)
		# rotating target brackets + chevrons pointing in
		var rr := WEAK_R + 14.0 + 6.0 * k
		for i in 4:
			var a := t * 2.0 + TAU * float(i) / 4.0
			m.arc(wp, rr, a, a + 0.8, Color(1, 1, 1, 0.95), 4.0, 8)
		for i in 3:
			var f := fposmod(t * 1.6 + float(i) / 3.0, 1.0)
			m.chevron(wp + Vector2(0, WEAK_R + 90.0 - 60.0 * f), Vector2.UP, 14.0, Art.a(Color.WHITE, 0.9 * (1.0 - f)), 5.0)
	else:
		var dark: Color = _cols[2]
		var plate := Art.circle_pts(wp, WEAK_R, 8)
		m.convex(Art.shifted(plate, Vector2(0, 4)), Color(0, 0, 0, 0.25))
		m.gpoly(plate, Art.lgrad(plate, dark.lightened(0.35), dark.darkened(0.3)))
		m.line(plate, dark.darkened(0.5), 3.0, true)
		for i in 4:
			var a2 := TAU * float(i) / 4.0 + PI / 4.0
			m.circle(wp + Vector2(cos(a2), sin(a2)) * WEAK_R * 0.62, 4.0, dark.lightened(0.5), 8)


func _paint_cores(m: RefCounted) -> void:
	var acc: Color = _cols[3]
	for c in cores:
		var p: Vector2 = c.p
		var k := Art.pulse(float(c.t), 6.0)
		var fade := clampf(float(c.life) - float(c.t), 0.0, 1.0) if not bool(c.fly) else 1.0
		if bool(c.fly):
			var from: Vector2 = c.from
			m.seg(from.lerp(p, 0.6), p, Art.a(acc.lightened(0.4), 0.5), CORE_R * 0.9)
		m.fan(p, CORE_R * 2.4, Art.a(acc.lightened(0.3), (0.45 + 0.2 * k) * fade), Art.a(acc, 0.0), 22)
		var star := PackedVector2Array()
		for i in 12:
			var a := TAU * float(i) / 12.0 + float(c.t) * 2.0
			star.append(p + Vector2(cos(a), sin(a)) * (CORE_R if i % 2 == 0 else CORE_R * 0.62))
		m.convex(star, Art.a(acc.lightened(0.2), fade))
		m.line(star, Art.a(acc.darkened(0.4), fade), 2.5, true)
		m.circle(p, CORE_R * 0.42, Art.a(Color(1, 1, 0.95), fade), 14)
		m.sparkle(p + Vector2(-CORE_R * 0.3, -CORE_R * 0.35), 7.0, Art.a(Color.WHITE, fade), float(c.t))
		if not bool(c.fly) and float(c.t) > 0.5:
			m.arc(p, CORE_R + 10.0 + 4.0 * k, 0.0, TAU, Art.a(Color.WHITE, 0.55 * fade), 3.0, 20)


func _paint_lanes(m: RefCounted) -> void:
	var hz := _hz()
	for v in _atk.volleys:
		var st := _volley_state(v)
		var s: int = st[0]
		var f: float = st[1]
		for li in v.lanes:
			var r := _lane_rect(int(li))
			match s:
				1:
					var blink := 0.55 + 0.45 * sin(t * lerpf(10.0, 26.0, f))
					m.rect(r, Art.a(hz, 0.08 + 0.18 * f))
					Art.warn_dash(m, r.position, Vector2(r.position.x, r.end.y), style, t, blink, 4.0)
					Art.warn_dash(m, Vector2(r.end.x, r.position.y), r.end, style, t, blink, 4.0)
					Art.warn_icon(m, Vector2(r.get_center().x, view_h * 0.62), 26.0, style, blink)
					m.chevron(Vector2(r.get_center().x, view_h * 0.62 + 70.0), Vector2.DOWN, 18.0, Art.a(Art.warning(style), blink), 6.0)
				2:
					var ext := clampf(f / 0.15, 0.0, 1.0)
					var out := clampf((1.0 - f) / 0.15, 0.0, 1.0)
					var rr := Rect2(r.position, Vector2(r.size.x, r.size.y * ext))
					_slam_column(m, rr, hz, out)
				3:
					pass


## The slammed column, themed per world (goo / tentacle / vine / laser / magma / void).
func _slam_column(m: RefCounted, r: Rect2, hz: Color, k: float) -> void:
	var cx := r.get_center().x
	if Tuning.quality >= 1:
		m.set_fx(0.0, 0.0, Art.gflags(style))
		m.glow_seg(Vector2(cx, r.position.y), Vector2(cx, r.end.y), r.size.x * 0.9, Art.a(Art.hglow(style), 0.4 * k), Art.a(Art.hglow(style), 0.0))
		m.reset_fx()
	match world:
		"w4":
			Art.beam(m, Vector2(cx, r.position.y), Vector2(cx, r.end.y), r.size.x * 0.32, style, t, k)
			return
		_:
			pass
	var wob := 10.0 if world == "w2" or world == "w3" else 4.0
	var pts := PackedVector2Array()
	var n := 14
	for i in n + 1:
		var f := float(i) / float(n)
		pts.append(Vector2(r.position.x + sin(f * 9.0 + t * 8.0) * wob, lerpf(r.position.y, r.end.y, f)))
	for i in range(n, -1, -1):
		var f2 := float(i) / float(n)
		pts.append(Vector2(r.end.x + sin(f2 * 9.0 + t * 8.0 + 1.3) * wob, lerpf(r.position.y, r.end.y, f2)))
	var c_top := hz.lightened(0.25)
	var c_bot := hz.darkened(0.2)
	match world:
		"w2":
			c_top = Color("b47bff")
			c_bot = Color("6a35c8")
		"w3":
			c_top = Color("6fcf4a")
			c_bot = Color("2f7a2e")
		"w6":
			c_top = Color("6a3fd0")
			c_bot = Color("1d0f47")
	m.gpoly(pts, Art.vgrad(pts, Art.a(c_top, k), Art.a(c_bot, k)))
	m.line(pts, Art.a(hz.darkened(0.45), k), 3.0, true)
	# stripes / suckers / thorns down the column
	var y := r.position.y + 30.0
	var i3 := 0
	while y < r.end.y - 20.0:
		match world:
			"w2":
				m.circle(Vector2(cx + (14.0 if i3 % 2 == 0 else -14.0), y), 11.0, Art.a(Color("ffb8f0"), 0.9 * k), 12)
			"w3":
				m.tri(Vector2(r.position.x, y), Vector2(r.position.x - 16.0, y + 10.0), Vector2(r.position.x, y + 20.0), Art.a(Color("ffe14d"), k))
				m.tri(Vector2(r.end.x, y + 30.0), Vector2(r.end.x + 16.0, y + 40.0), Vector2(r.end.x, y + 50.0), Art.a(Color("ffe14d"), k))
			"w5":
				m.seg(Vector2(cx - r.size.x * 0.3, y), Vector2(cx + r.size.x * 0.25, y + 26.0), Art.a(Color("ffe07a"), 0.9 * k), 5.0)
			"w6":
				m.sparkle(Vector2(cx + sin(y) * r.size.x * 0.3, y), 7.0, Art.a(Color.WHITE, 0.9 * k), y)
			_:
				m.seg(Vector2(r.position.x + 6.0, y + 18.0), Vector2(r.end.x - 6.0, y - 6.0), Art.a(Color(1, 1, 1, 0.35), k), 10.0)
		y += 64.0
		i3 += 1
	m.seg(Vector2(r.position.x + 14.0, r.position.y + 10.0), Vector2(r.position.x + 14.0, r.end.y - 10.0), Art.a(Color.WHITE, 0.45 * k), 4.0)


func _paint_drops(m: RefCounted) -> void:
	var hz := _hz()
	var tel := float(_atk.tel)
	for o in _atk.orbs:
		var x: float = o.x
		var tt := float(_atk.t) - float(o.start)
		if tt < 0.0:
			continue
		if tt < tel:
			var f := tt / tel
			var blink := 0.55 + 0.45 * sin(t * lerpf(10.0, 26.0, f))
			Art.warn_dash(m, Vector2(x, TOP_Y + 40.0), Vector2(x, view_h - 40.0), style, t, blink * 0.7, 3.0)
			Art.warn_icon(m, Vector2(x, TOP_Y + 10.0), 20.0, style, blink)
			m.arc(Vector2(x, view_h - 70.0), ORB_R + 8.0, 0.0, TAU, Art.a(hz, 0.4 + 0.4 * f), 3.0, 20)
			continue
		var y := _orb_y(o)
		if y > view_h + 60.0:
			continue
		var p := Vector2(x, y)
		m.seg(p - Vector2(0, 90.0), p, Art.a(hz.lightened(0.3), 0.3), ORB_R * 1.2)
		_orb(m, p, ORB_R, hz)


func _orb(m: RefCounted, p: Vector2, r: float, hz: Color) -> void:
	if Tuning.quality >= 1:
		m.set_fx(0.0, 0.0, Art.gflags(style))
		m.fan(p, r * 1.9, Art.a(Art.hglow(style), 0.45), Art.a(Art.hglow(style), 0.0), 18)
		m.reset_fx()
	match world:
		"w1":
			var gd := PackedVector2Array()
			for i in 16:
				var a := TAU * float(i) / 16.0
				gd.append(p + Vector2(cos(a) * r, sin(a) * r * (0.85 if sin(a) < 0 else 1.0)))
			m.gpoly(gd, Art.lgrad(gd, hz.lightened(0.45), hz.darkened(0.2)))
			m.line(gd, hz.darkened(0.5), 2.0, true)
			for i in 5:
				var a2 := float(i) * 1.3
				m.circle(p + Vector2(cos(a2), sin(a2)) * r * 0.55, 3.0, Color(1, 1, 1, 0.8), 6)
		"w5":
			Art.spiky_orb(m, p, r * 0.8, t * 3.0, style)
			m.circle(p, r * 0.4, Color("ffe07a"), 12)
		"w3":
			m.convex(Art.ellipse_pts(p, r * 0.75, r, 0.0, 18), Color("8a5a2a"))
			m.line(Art.ellipse_pts(p, r * 0.75, r, 0.0, 18), Color("4a2a10"), 2.0, true)
			m.convex(Art.ellipse_pts(p + Vector2(0, -r * 0.9), r * 0.45, r * 0.2, 0.3, 10), Color("6fcf4a"))
		_:
			Art.spiky_orb(m, p, r * 0.78, t * 2.0, style)
			Art.orb_face(m, p, r * 0.78, style)


func _paint_wave(m: RefCounted) -> void:
	var hz := _hz()
	var tel := float(_atk.tel)
	for b in _atk.bars:
		var gx: float = b.gx
		var tt := float(_atk.t) - float(b.start)
		if tt < 0.0:
			continue
		if tt < tel:
			var f := tt / tel
			var blink := 0.55 + 0.45 * sin(t * lerpf(10.0, 26.0, f))
			var y0 := WAVE_Y0
			Art.warn_dash(m, Vector2(0, y0), Vector2(gx - WAVE_GAP * 0.5, y0), style, t, blink, 5.0)
			Art.warn_dash(m, Vector2(gx + WAVE_GAP * 0.5, y0), Vector2(W, y0), style, t, blink, 5.0)
			# the safe gap: a bright column guide all the way down
			m.rect(Rect2(gx - WAVE_GAP * 0.5, y0, WAVE_GAP, view_h - y0), Art.a(Color.WHITE, 0.07 + 0.08 * blink))
			for i in 3:
				var cy := lerpf(y0 + 120.0, view_h - 140.0, float(i) / 2.0)
				m.chevron(Vector2(gx, cy), Vector2.DOWN, 22.0, Art.a(Color.WHITE, 0.8 * blink), 6.0)
			continue
		var y := _bar_y(b)
		if y > view_h + 60.0:
			continue
		var segs := [[-20.0, gx - WAVE_GAP * 0.5], [gx + WAVE_GAP * 0.5, W + 20.0]]
		for sgm in segs:
			var x0: float = sgm[0]
			var x1: float = sgm[1]
			if x1 - x0 < 4.0:
				continue
			if world == "w4":
				Art.beam(m, Vector2(x0, y), Vector2(x1, y), WAVE_TH * 0.32, style, t, 1.0)
				continue
			var r := Rect2(x0, y - WAVE_TH * 0.5, x1 - x0, WAVE_TH)
			var pts := Art.rrect(r, WAVE_TH * 0.45, 4)
			if Tuning.quality >= 1:
				m.set_fx(0.0, 0.0, Art.gflags(style))
				m.glow_seg(Vector2(x0, y), Vector2(x1, y), WAVE_TH * 1.4, Art.a(Art.hglow(style), 0.4), Art.a(Art.hglow(style), 0.0))
				m.reset_fx()
			var top := hz.lightened(0.3)
			var bot := hz.darkened(0.25)
			if world == "w2":
				top = Color("4a2a8a")
				bot = Color("1a0a3a")
			m.gpoly(pts, Art.vgrad(pts, top, bot))
			m.line(pts, hz.darkened(0.5), 2.5, true)
			var x := x0 + 16.0
			while x < x1 - 16.0:
				m.tri(Vector2(x - 9, y + WAVE_TH * 0.5), Vector2(x + 9, y + WAVE_TH * 0.5), Vector2(x, y + WAVE_TH * 0.5 + 14.0), hz.darkened(0.1))
				x += 34.0
		# gap edge posts
		m.circle(Vector2(gx - WAVE_GAP * 0.5, y), WAVE_TH * 0.42, Art.warning(style), 12)
		m.circle(Vector2(gx + WAVE_GAP * 0.5, y), WAVE_TH * 0.42, Art.warning(style), 12)


func _paint_radial(m: RefCounted) -> void:
	var hz := _hz()
	var mo := _mouth()
	var tt := float(_atk.t)
	var tel := float(_atk.tel)
	if tt < tel:
		var f := tt / tel
		var blink := 0.55 + 0.45 * sin(t * lerpf(10.0, 26.0, f))
		m.fan(mo, 40.0 + 60.0 * f, Art.a(hz.lightened(0.3), 0.7 * blink), Art.a(hz, 0.0), 20)
		for a in _atk.angs:
			var d := Vector2(cos(float(a)), sin(float(a)))
			m.dashed(mo + d * 50.0, mo + d * (180.0 + 160.0 * f), Art.a(Art.warning(style), 0.5 * blink), 3.0, 12.0, 10.0, t * 80.0)
		return
	var dd := _radial_d()
	for a in _atk.angs:
		var p := mo + Vector2(cos(float(a)), sin(float(a))) * dd
		if p.y > view_h + 60.0 or p.x < -60.0 or p.x > W + 60.0:
			continue
		_orb(m, p, RADIAL_R, hz)
