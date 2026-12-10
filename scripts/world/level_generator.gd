class_name LevelGenerator
extends Node2D
## The scrolling World (owner: world agent): game sets position.y = scroll distance. Obstacles live in an internal
## layer child (drawn below the DropletField child); they are spawned in pattern "bands" ahead of the view
## (above the screen, negative local y), ticked every physics frame, and recycled into per-kind pools after
## scrolling below the screen.

signal pattern_started(pattern_id: String, first_time: bool, hint: String)  ## hint: "" or "squeeze"/"split"/...

const Patterns := preload("res://scripts/world/patterns.gd")
const KIND_SCRIPTS := {
	"block": preload("res://scripts/world/obstacles/block.gd"),
	"wall_gap": preload("res://scripts/world/obstacles/wall_gap.gd"),
	"squeeze_gate": preload("res://scripts/world/obstacles/squeeze_gate.gd"),
	"tunnel": preload("res://scripts/world/obstacles/tunnel.gd"),
	"spinner": preload("res://scripts/world/obstacles/spinner.gd"),
	"blade": preload("res://scripts/world/obstacles/blade.gd"),
	"mover": preload("res://scripts/world/obstacles/mover.gd"),
	"crusher": preload("res://scripts/world/obstacles/crusher.gd"),
	"pulse_gap": preload("res://scripts/world/obstacles/pulse_gap.gd"),
	"bouncer": preload("res://scripts/world/obstacles/bouncer.gd"),
	"magnet": preload("res://scripts/world/obstacles/magnet.gd"),
	"laser": preload("res://scripts/world/obstacles/laser.gd"),
	"safe_bubble": preload("res://scripts/world/obstacles/safe_bubble.gd"),
	"spike_row": preload("res://scripts/world/obstacles/spike_row.gd"),
	"jelly_wall": preload("res://scripts/world/obstacles/jelly_wall.gd"),
	"chomper": preload("res://scripts/world/obstacles/chomper.gd"),
	"ring_gate": preload("res://scripts/world/obstacles/ring_gate.gd"),
	"fan": preload("res://scripts/world/obstacles/fan.gd"),
	"goo_puddle": preload("res://scripts/world/obstacles/goo_puddle.gd"),
	"rain": preload("res://scripts/world/obstacles/rain.gd"),
	"chaser": preload("res://scripts/world/obstacles/chaser.gd"),
}
## v1.2 adventure: scripted-course-only kinds (never picked by patterns; kept apart from KIND_SCRIPTS).
const COURSE_SCRIPTS := {
	"finish_line": preload("res://scripts/world/obstacles/finish_line.gd"),
	"boss": preload("res://scripts/world/obstacles/boss.gd"),
}
## Pool size created at setup per kind (no instancing hitch when a kind first appears).
const PREWARM := {"block": 6, "wall_gap": 3, "spike_row": 4, "blade": 3, "spinner": 2, "laser": 3, "chomper": 3,
	"jelly_wall": 3, "rain": 2, "fan": 2, "goo_puddle": 2, "ring_gate": 2, "safe_bubble": 2, "bouncer": 2, "mover": 2,
	"crusher": 2, "pulse_gap": 3, "magnet": 2, "squeeze_gate": 2, "tunnel": 1, "chaser": 1}
const EVENT_DURATION := {"droplet_rain": 8.0, "rush": 8.0, "chaser": 14.0}
const RAIN_RATE := 9.0           ## droplets per second during "droplet_rain"
const BUILD_BUDGET_US := 900     ## per-frame time budget for building queued obstacles (art + shapes)
const BUILD_FORCE_MARGIN := 650.0 ## queued obstacles closer than this above the view top are built immediately
const AHEAD_SCREENS := 1.25     ## keep content spawned at least this many screens above the view top
const DESPAWN_MARGIN := 140.0
const REGISTER_GROW := 200.0
const HEART_INTERVAL := 14.0
const MULTI_INTERVAL := 22.0

var droplets: DropletField
var theme_id := "candy"
var modifier := "none"
var rng := RandomNumberGenerator.new()
var hp_missing := false          ## set by the game while HP < MAX_HP (hearts may spawn)
var current_event := ""          ## "" | "droplet_rain" | "rush" | "gauntlet" | "chaser" (cleared when the world is done)
var chaser: Node2D = null        ## the Goo Monster while the "chaser" event runs (retreat(), is_done(), top_y())

# --- pattern build context (read by patterns.gd) ---
var lvl := 0                     ## integer level used for the current band
var lf := 0.0                    ## level fraction 0..1
var mirror := false              ## current band is mirrored horizontally
var style: Dictionary = {}

var _lib: Array = []
var _patterns: RefCounted
var _layer: Node2D
var _active: Array = []
var _pool: Dictionary = {}
var _bands: Array = []           ## {id, top, bottom, hint, first, announced}
var _recent: Array[String] = []
var _seen: Dictionary = {}
var _last_hard := false
var _next_y := 0.0               ## local y of the bottom edge of the next band
var _started := false
var _time := 0.0
var _difficulty := 0.0
var _scroll_speed := 0.0
var _since_heart := 0.0
var _since_multi := 0.0
var _band_drops: Array = []      ## [Vector2 pos, bool risky, String kind]
var _cur_id := ""
var _cur_hint := ""
var _band_count := 0
var _seed := 0
var _event_left := 0.0
var _rain_acc := 0.0
var _gauntlet: Array = []        ## queued pattern ids (last: "reward_chest")
var _chest_bottom := INF         ## local y of the gauntlet reward band bottom once spawned
var _gold_left := 0              ## chaser: golden droplets still to place in upcoming gaps
var _top_local := 0.0
var _bottom_local := 0.0
var _by_id: Dictionary = {}
var _pending: Array = []         ## [node, params, difficulty, style] spawned but not yet set up (time-sliced)
var _defer := false

# --- v1.2 adventure: scripted course (set_course). Empty `course` = endless mode (untouched). ---------------
const ARENA_CLEAR := 720.0       ## no obstacle band within this distance below the boss arena marker
const CP_BAND_H := 360.0
var course: Dictionary = {}
var finish_local := INF          ## local y of the finish line (moves to the real line once it is placed)
var checkpoint_local := INF      ## local y of the checkpoint line
var arena_local := INF           ## local y of the boss arena marker
var finish_node: Node2D = null
var checkpoint_node: Node2D = null
var boss: Node2D = null
var boss_spawned := false
var _c_intro: Array = []
var _c_outro: Array = []
var _c_pool: Dictionary = {}
var _c_stage := ""               ## "" | "outro" | "arena" | "done"
var _c_peeked: Dictionary = {}
var _c_peek_q := false           ## the peeked pattern comes from the intro / outro queue
var _cp_spawned := false
var _cp_snap: Dictionary = {}
var _refill := false


func _init() -> void:
	_layer = Node2D.new()
	_layer.name = "Obstacles"
	add_child(_layer)
	_patterns = Patterns.new()
	_lib = _patterns.library()
	for p in _lib:
		_by_id[p.id] = p


func setup(p_seed: int, p_theme_id: String, p_modifier: String) -> void:
	rng.seed = p_seed
	_seed = p_seed
	theme_id = p_theme_id
	modifier = p_modifier
	style = ThemeStyles.get_style(theme_id)
	if droplets == null:
		droplets = DropletField.new()
		droplets.name = "DropletField"
	if droplets.get_parent() == null:
		add_child(droplets)
	elif droplets.get_parent() == self:
		move_child(droplets, -1)
	droplets.setup(theme_id, p_seed)
	reset()
	_prewarm()
	rng.seed = p_seed


## Instance the obstacle pools up front so a kind's first appearance never instantiates nodes mid-run.
func _prewarm() -> void:
	for k in PREWARM:
		if not _pool.has(k):
			_pool[k] = []
		var arr: Array = _pool[k]
		while arr.size() < int(PREWARM[k]):
			var o: Node2D = (KIND_SCRIPTS[k] as GDScript).new()
			o.kind = k
			arr.append(o)


## Theme change mid-run (zones): only NEW spawns use the new look; droplets switch palette for new spawns.
func set_theme(id: String) -> void:
	theme_id = id
	style = ThemeStyles.get_style(id)
	if droplets != null and droplets.has_method("set_theme"):
		droplets.set_theme(id)


# ---------------------------------------------------------------------------------------------------------------
# Run events
# ---------------------------------------------------------------------------------------------------------------

## Start a world event. Returns its expected duration in seconds (the game may end it earlier with end_event()).
## The world clears `current_event` by itself when it is done (gauntlet chest passed, chaser gone, time over).
##   droplet_rain: droplets sprinkle from the top of the screen.   rush: only easy patterns + droplet rivers.
##   gauntlet: a queued sequence of the hardest patterns allowed at this level, then a reward chest of rares.
##   chaser: the Goo Monster rises from the screen bottom (see `chaser`); 3 golden droplets wait in the gaps ahead.
func start_event(id: String) -> float:
	if current_event != "":
		end_event()
	current_event = id
	_event_left = float(EVENT_DURATION.get(id, 10.0))
	match id:
		"droplet_rain":
			_rain_acc = 0.0
		"gauntlet":
			_gauntlet = _gauntlet_sequence()
			_chest_bottom = INF
			var dist := _top_local - _next_y
			for pid in _gauntlet:
				var p: Dictionary = _by_id.get(pid, {})
				dist += float(p.get("height", 500.0)) + _speed_estimate() * Tuning.MIN_REACTION_TIME + 90.0
			_event_left = dist / maxf(60.0, _speed_estimate()) + 3.0
		"chaser":
			_spawn_chaser()
		"rush":
			pass
		_:
			current_event = ""
			return 0.0
	return _event_left


func end_event() -> void:
	if chaser != null and is_instance_valid(chaser):
		chaser.retreat()
	_gauntlet.clear()
	_gold_left = 0
	current_event = ""


func get_chaser() -> Node2D:
	return chaser if chaser != null and is_instance_valid(chaser) else null


## Burst of droplets around a local position (jelly walls popping, chests). kind "" = common.
func burst_drops(local_pos: Vector2, n: int, kind: String = "", spread: float = 60.0) -> void:
	for i in n:
		var ang := TAU * float(i) / float(maxi(n, 1)) + rng.randf() * 0.4
		var d := Vector2(cos(ang), sin(ang) * 0.7)
		var k := kind if (kind != "" and i == 0) else "common"
		var p := local_pos + Vector2(d.x * spread * 0.5, d.y * 18.0)
		droplets.spawn(k, p, d * rng.randf_range(260.0, 520.0) + Vector2(0, -120.0))


func _spawn_chaser() -> void:
	var prev_id := _cur_id
	var prev_hint := _cur_hint
	_cur_id = "event_chaser"
	_cur_hint = ""
	var c: Node2D = add("chaser", _bottom_local, {"reach": 170.0, "surge": by_level(50.0, 70.0)})
	_cur_id = prev_id
	_cur_hint = prev_hint
	_layer.move_child(c, -1)
	chaser = c
	# golden droplets: in the free gaps between upcoming bands, then in newly spawned gaps
	_gold_left = 3
	var gaps := _band_gaps()
	for gy in gaps:
		if _gold_left <= 0:
			break
		if gy < _bottom_local - 520.0 and gy > _top_local - 900.0:
			_place_gold(gy)


func _band_gaps() -> Array:
	var out: Array = []
	for i in range(1, _bands.size()):
		var a: Dictionary = _bands[i - 1]
		var b: Dictionary = _bands[i]
		out.append((float(a.top) + float(b.bottom)) * 0.5)
	out.sort()
	out.reverse()          # nearest (largest y) first
	return out


func _place_gold(local_y: float) -> void:
	_gold_left -= 1
	droplets.spawn("rare", Vector2(rng.randf_range(170.0, 550.0), local_y))


func _gauntlet_sequence() -> Array:
	var hard: Array = []
	var easy: Array = []
	for p in _lib:
		if p.get("event_only", false) or p.get("grace_only", false) or int(p.min_level) > lvl + 1 or p.get("breather", false):
			continue
		if p.hard:
			hard.append(p)
		elif int(p.min_level) >= mini(lvl, 3):
			easy.append(p)
	var seq: Array = []
	var used := {}
	for i in 4:
		var src: Array = hard if (i % 2 == 0 and not hard.is_empty()) else easy
		if src.is_empty():
			src = easy if not easy.is_empty() else hard
		var best: Dictionary = {}
		var best_w := -1.0
		for p in src:
			if used.has(p.id) or _recent.has(p.id):
				continue
			# prefer set-pieces and the toughest patterns allowed
			var w := float(p.min_level) + (4.0 if p.get("set_piece", false) else 0.0) + rng.randf() * 3.0
			if w > best_w:
				best_w = w
				best = p
		if best.is_empty():
			break
		used[best.id] = true
		seq.append(best.id)
	seq.append("reward_chest")
	return seq


func _update_event(dt: float) -> void:
	if current_event == "":
		return
	match current_event:
		"droplet_rain":
			_event_left -= dt
			_rain_acc += dt * RAIN_RATE
			while _rain_acc >= 1.0:
				_rain_acc -= 1.0
				var y := _top_local - rng.randf_range(20.0, 180.0)
				droplets.spawn("rare" if rng.randf() < 0.04 else "common", Vector2(rng.randf_range(50.0, 670.0), y), Vector2(rng.randf_range(-30.0, 30.0), 140.0))
			if _event_left <= 0.0:
				current_event = ""
		"rush":
			_event_left -= dt
			if _event_left <= 0.0:
				current_event = ""
		"gauntlet":
			if _chest_bottom < INF and _chest_bottom > (_top_local + _bottom_local) * 0.5:
				current_event = ""
		"chaser":
			_event_left -= dt
			if chaser == null or not is_instance_valid(chaser):
				current_event = ""


## Advance: tick obstacles, spawn ahead of `view` (screen rect), despawn below.
## difficulty: 0..Tuning.MAX_LEVEL (float). in_grace: true during the opening grace period.
func update_world(dt: float, scroll: float, scroll_speed: float, difficulty: float, view: Rect2, in_grace: bool) -> void:
	_time += dt
	_since_heart += dt
	_since_multi += dt
	_difficulty = clampf(difficulty, 0.0, float(Tuning.MAX_LEVEL))
	_scroll_speed = scroll_speed
	var top_local := view.position.y - scroll
	var bottom_local := view.end.y - scroll
	_top_local = top_local
	_bottom_local = bottom_local
	# the first call prefills the whole look-ahead; afterwards at most ONE band per frame (no spawn hitch)
	var max_bands := 1
	if not _started:
		_started = true
		_next_y = top_local + view.size.y * 0.5
		_spawn_band(true)
		max_bands = 12
	elif _refill:                     # v1.2 adventure: refill after a checkpoint rewind
		_refill = false
		max_bands = 12
	_defer = max_bands == 1
	var guard := 0
	while _next_y > top_local - view.size.y * AHEAD_SCREENS and guard < max_bands:
		_spawn_band(in_grace)
		guard += 1
	_defer = false
	_build_pending(top_local, false)
	_update_event(dt)
	if not course.is_empty():         # v1.2 adventure
		_update_course(top_local, view.size.y)
	if chaser != null:
		if not is_instance_valid(chaser):
			chaser = null
		else:
			chaser.anchor(bottom_local)
			if chaser.is_done():
				var ci := _active.find(chaser)
				if ci >= 0:
					_recycle(ci)
				chaser = null
	# tick + recycle
	var vis_top := top_local - 120.0
	var vis_bot := bottom_local + 120.0
	var i := _active.size() - 1
	while i >= 0:
		var o: Node2D = _active[i]
		var oy: float = o.position.y
		var hh: float = o.height * 0.5
		if oy - hh > bottom_local + DESPAWN_MARGIN:
			_recycle(i)
		else:
			o.scroll_speed = scroll_speed
			o.set_on_screen(oy + hh >= vis_top and oy - hh <= vis_bot)
			o.tick(dt)
		i -= 1
	# announce bands as they enter the view
	for b in _bands:
		if not b.announced and b.bottom > top_local:
			b.announced = true
			pattern_started.emit(b.id, b.first, b.hint)
	while not _bands.is_empty() and (_bands[0] as Dictionary).top > bottom_local + DESPAWN_MARGIN:
		_bands.remove_at(0)


## Rebuild collision data from obstacles near `view` into cw (does NOT clear cw.bounds).
func register_collisions(cw: CollisionWorld, view: Rect2) -> void:
	var inv := get_global_transform().affine_inverse()
	var g := view.grow(REGISTER_GROW)
	var a := inv * g.position
	var b := inv * g.end
	var lo := minf(a.y, b.y)
	var hi := maxf(a.y, b.y)
	for o in _active:
		var y: float = o.position.y
		var hh: float = o.height * 0.5
		if y + hh >= lo and y - hh <= hi:
			o.register(cw)


## Called by the DropletField each frame with the live blobs: lets pads/bubbles react (squash, brighter shield).
func observe_blobs(blobs: Array) -> void:
	for o in _active:
		if o.on_screen:
			o.observe_blobs(blobs)


func get_obstacles() -> Array:
	return _active


## Active band descriptors {id, top, bottom, hint, first} (local y, top < bottom).
func get_bands() -> Array:
	return _bands


func reset() -> void:
	for i in range(_active.size() - 1, -1, -1):
		_recycle(i)
	for e in _pending:
		var po: Node2D = e[0]
		if not _pool.has(po.kind):
			_pool[po.kind] = []
		(_pool[po.kind] as Array).append(po)
	_pending.clear()
	_bands.clear()
	_recent.clear()
	_seen.clear()
	_last_hard = false
	_started = false
	_next_y = 0.0
	_course_reset()
	_time = 0.0
	_since_heart = 0.0
	_since_multi = 0.0
	_band_count = 0
	hp_missing = false
	current_event = ""
	chaser = null
	_gauntlet.clear()
	_gold_left = 0
	_chest_bottom = INF
	if droplets != null:
		droplets.clear()


# ---------------------------------------------------------------------------------------------------------------
# Pattern API (used by patterns.gd)
# ---------------------------------------------------------------------------------------------------------------

## Spawn an obstacle of `kind` centred at local y with params. Returns the node.
## While streaming (after the initial prefill) the build (art + shapes) is queued and time-sliced over the next
## frames; the returned node is then not set up yet (patterns never touch it).
func add(kind: String, y: float, params: Dictionary) -> Node2D:
	var o: Node2D = _take(kind)
	o.position = Vector2(0, y)
	o.prepare(kind, rng.randi(), _cur_id, _cur_hint)
	o.host = self
	if modifier == "bouncy":
		o.solid_bounce = 0.85
	if modifier == "magnet_storm":
		o.strength_mult = 1.45
	if _defer:
		_pending.append([o, params, _difficulty, style, _time])
		return o
	o.setup(params, style, _difficulty)
	_layer.add_child(o)
	_active.append(o)
	return o


## Set up queued obstacles within the frame budget (always at least one; everything near the view at once).
func _build_pending(top_local: float, all: bool) -> void:
	if _pending.is_empty():
		return
	var u0 := Time.get_ticks_usec()
	var done := 0
	while not _pending.is_empty():
		var e: Array = _pending[0]
		var o: Node2D = e[0]
		var urgent: bool = o.position.y > top_local - BUILD_FORCE_MARGIN
		if not all and not urgent and done > 0 and Time.get_ticks_usec() - u0 > BUILD_BUDGET_US:
			break
		_pending.remove_at(0)
		o.setup(e[1], e[3], e[2])
		o.t = _time - float(e[4])      # keep phase relations inside a band (rhythm patterns)
		_layer.add_child(o)
		_active.append(o)
		done += 1


## Queue a droplet at a local position. risky = on a riskier line (may become rare).
func drop(p: Vector2, risky: bool = false, kind: String = "") -> void:
	_band_drops.append([p, risky, kind])


func drop_line(pa: Vector2, pb: Vector2, n: int, risky: bool = false) -> void:
	var cnt := n * 2 - 1 if modifier == "rich" else n
	for i in cnt:
		var f := 0.5 if cnt == 1 else float(i) / float(cnt - 1)
		drop(pa.lerp(pb, f), risky)


func drop_arc(c: Vector2, r: float, a0: float, a1: float, n: int, risky: bool = false) -> void:
	var cnt := n * 2 - 1 if modifier == "rich" else n
	for i in cnt:
		var f := 0.5 if cnt == 1 else float(i) / float(cnt - 1)
		var ang := lerpf(a0, a1, f)
		drop(c + Vector2(cos(ang), sin(ang)) * r, risky)


## Droplets along a smooth (Catmull-Rom) path through `pts`, spaced ~`spacing` px.
func drop_path(pts: PackedVector2Array, spacing: float = 56.0, risky: bool = false) -> void:
	if pts.size() < 2:
		for p in pts:
			drop(p, risky)
		return
	if modifier == "rich":
		spacing *= 0.5
	var dense := PackedVector2Array()
	for i in pts.size() - 1:
		var p0 := pts[maxi(i - 1, 0)]
		var p1 := pts[i]
		var p2 := pts[i + 1]
		var p3 := pts[mini(i + 2, pts.size() - 1)]
		for k in 12:
			var t := float(k) / 12.0
			dense.append(_catmull(p0, p1, p2, p3, t))
	dense.append(pts[pts.size() - 1])
	var acc := 0.0
	drop(dense[0], risky)
	for i in range(1, dense.size()):
		acc += dense[i - 1].distance_to(dense[i])
		if acc >= spacing:
			acc = 0.0
			drop(dense[i], risky)


func _catmull(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


## Mirror helper for x coordinates of the current band.
func X(x: float) -> float:
	return Tuning.VIEW_W - x if mirror else x


func side(s: String) -> String:
	if not mirror:
		return s
	return "right" if s == "left" else ("left" if s == "right" else s)


## Lerp by level fraction (speeds / sizes scale with level, capped by construction).
func by_level(a: float, b: float) -> float:
	return lerpf(a, b, lf)


func rf(a: float, b: float) -> float:
	return rng.randf_range(a, b)


func ri(a: int, b: int) -> int:
	return rng.randi_range(a, b)


func chance(p: float) -> bool:
	return rng.randf() < p


# ---------------------------------------------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------------------------------------------

func _take(kind: String) -> Node2D:
	var arr: Array = _pool.get(kind, [])
	if arr.size() > 0:
		return arr.pop_back()
	var scr: GDScript = KIND_SCRIPTS.get(kind, COURSE_SCRIPTS.get(kind, KIND_SCRIPTS["block"]))   # v1.2 adventure
	return scr.new()


func _recycle(i: int) -> void:
	var o: Node2D = _active[i]
	_active.remove_at(i)
	if o.get_parent() == _layer:
		_layer.remove_child(o)
	if not _pool.has(o.kind):
		_pool[o.kind] = []
	(_pool[o.kind] as Array).append(o)


func _exit_tree() -> void:
	pass


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for k in _pool:
			for o in _pool[k]:
				if is_instance_valid(o):
					(o as Node).free()
		_pool.clear()


## Expected scroll speed (px/s) for spacing / rhythm sync (patterns.gd).
func speed_estimate() -> float:
	return _speed_estimate()


func _speed_estimate() -> float:
	var formula := minf(Tuning.SCROLL_MAX, Tuning.SCROLL_BASE + Tuning.SCROLL_PER_LEVEL * _difficulty)
	return maxf(_scroll_speed, formula)


func _spawn_band(in_grace: bool) -> void:
	lvl = int(floor(_difficulty))
	lf = clampf(_difficulty / float(Tuning.MAX_LEVEL), 0.0, 1.0)
	if not course.is_empty():         # v1.2 adventure
		_spawn_course_band(in_grace)
		return
	var p: Dictionary = {}
	if current_event == "gauntlet" and not _gauntlet.is_empty():
		var nxt: Dictionary = _by_id.get(_gauntlet[0], {})
		# never two hard bands in a row: let one normal band through first if needed
		if not (_last_hard and bool(nxt.get("hard", false))):
			p = nxt
			_gauntlet.pop_front()
	if p.is_empty():
		p = _choose(in_grace)
	_build_band(p, in_grace)


func _band_gap(p: Dictionary) -> float:
	var gap := maxf(130.0, _speed_estimate() * Tuning.MIN_REACTION_TIME + 30.0)
	if p.hard:
		gap += 60.0
	return gap + float(p.get("gap_extra", 0.0))


func _build_band(p: Dictionary, in_grace: bool) -> void:
	mirror = rng.randf() < 0.5
	_cur_id = p.id
	_cur_hint = p.hint
	_band_drops.clear()
	var bottom := _next_y
	var built: Variant = (p.build as Callable).call(self, bottom, lvl)
	var h: float = float(built) if (built is float or built is int) and float(built) > 0.0 else float(p.height)
	_flush_drops(in_grace)
	var first := not _seen.has(p.id)
	_seen[p.id] = true
	_bands.append({"id": p.id, "top": bottom - h, "bottom": bottom, "hint": p.hint, "first": first, "announced": false, "hard": p.hard})
	_recent.append(p.id)
	while _recent.size() > 3:
		_recent.remove_at(0)
	_last_hard = p.hard
	_band_count += 1
	if p.id == "reward_chest":
		_chest_bottom = bottom
	var gap := _band_gap(p)
	_next_y = bottom - h - gap
	# event extras in the free gap above the band
	var gy := bottom - h - gap * 0.5
	if current_event == "rush":
		var x0 := rng.randf_range(200.0, 520.0)
		for k in 5:
			var f := float(k) / 4.0
			droplets.spawn("common", Vector2(x0 + sin(f * PI * 1.5 + x0) * 110.0, bottom - h - 25.0 - f * (gap - 50.0)))
	elif current_event == "chaser" and _gold_left > 0:
		_place_gold(gy)


func _choose(in_grace: bool) -> Dictionary:
	var cands: Array = []
	var weights: Array[float] = []
	var total := 0.0
	for relax in 3:
		cands.clear()
		weights.clear()
		total = 0.0
		for p in _lib:
			if p.get("event_only", false):
				continue
			if in_grace and not p.grace:
				continue
			if current_event == "rush" and (p.hard or p.get("set_piece", false)):
				continue
			if not in_grace and p.get("grace_only", false):
				continue
			if lvl < int(p.min_level) or lvl > int(p.max_level):
				continue
			if relax < 2 and (_recent.has(p.id) or _gauntlet.has(p.id)):
				continue
			if relax < 1 and _last_hard and p.hard:
				continue
			var w := _weight_of(p)
			if w <= 0.0:
				continue
			cands.append(p)
			weights.append(w)
			total += w
		if not cands.is_empty():
			break
	if cands.is_empty():
		return _lib[0]
	var r := rng.randf() * total
	for i in cands.size():
		r -= weights[i]
		if r <= 0.0:
			return cands[i]
	return cands[cands.size() - 1]


func _weight_of(p: Dictionary) -> float:
	var w: float = lerpf(float(p.weight), float(p.get("weight_hi", p.weight)), lf)
	var kinds: Array = p.get("kinds", [])
	var tw: Variant = style.get("obstacle_weights", {})
	if tw is Dictionary and not (tw as Dictionary).is_empty() and kinds.size() > 0:
		var s := 0.0
		for k in kinds:
			s += float((tw as Dictionary).get(k, 1.0))
		w *= s / float(kinds.size())
	match modifier:
		"magnet_storm":
			if kinds.has("magnet"):
				w *= 3.5
		"bouncy":
			if kinds.has("bouncer"):
				w *= 3.0
		"split_frenzy":
			if p.hint == "split":
				w *= 3.0
	if not _seen.has(p.id) and int(p.min_level) > 0:
		w *= 1.8
	# breathers come after hard stretches
	if p.get("breather", false):
		w *= 2.5 if _last_hard else 0.6
	return w


func _flush_drops(in_grace: bool) -> void:
	if _band_drops.is_empty():
		return
	var n := _band_drops.size()
	var kinds: Array[String] = []
	kinds.resize(n)
	for i in n:
		var forced: String = _band_drops[i][2]
		kinds[i] = forced if forced != "" else "common"
	# rare on a risky line
	var risky: Array[int] = []
	var safe: Array[int] = []
	for i in n:
		if kinds[i] != "common":
			continue
		if _band_drops[i][1]:
			risky.append(i)
		else:
			safe.append(i)
	if risky.size() > 0 and rng.randf() < lerpf(0.35, 0.55, lf):
		kinds[risky[rng.randi() % risky.size()]] = "rare"
	elif not in_grace and safe.size() > 3 and rng.randf() < 0.05:
		kinds[safe[safe.size() - 1]] = "rare"
	# heart: only while the player is hurt, on the safe route
	if hp_missing and _since_heart > HEART_INTERVAL and safe.size() > 0:
		var hi := safe[safe.size() / 2]
		if kinds[hi] == "common":
			kinds[hi] = "heart"
			_since_heart = 0.0
	# multi: rarely, after the opening
	if not in_grace and lvl >= 1 and _since_multi > MULTI_INTERVAL and safe.size() >= 3 and rng.randf() < 0.12:
		var mi := safe[safe.size() / 3]
		if kinds[mi] == "common":
			kinds[mi] = "multi"
			_since_multi = 0.0
	for i in n:
		droplets.spawn(kinds[i], _band_drops[i][0])
	_band_drops.clear()


# ===============================================================================================================
# v1.2 adventure: scripted courses (owner: adventure agent). world.set_course(spec) switches this generator from
# endless picking to a level script: intro patterns in order, then the weighted pool (no repeats among the last 3,
# never two hard bands in a row), outro patterns right before the finish line, a checkpoint line halfway (levels
# >= 5), or -- on boss levels -- an approach stretch, the arena marker and the boss (screen-anchored).
# spec: {id, intro: [ids], outro: [ids], pool: {id: weight}, finish: px of scroll, checkpoint: bool,
#        [boss: "w1".."w6", boss_hp, arena_at: px of scroll]}
# ===============================================================================================================

func set_course(spec: Dictionary) -> void:
	course = spec.duplicate(true)
	for k in ["finish_line", "boss"]:
		if not _pool.has(k):
			_pool[k] = []
		var want := 2 if k == "finish_line" else 1
		while (_pool[k] as Array).size() < want:
			var o: Node2D = (COURSE_SCRIPTS[k] as GDScript).new()
			o.kind = k
			(_pool[k] as Array).append(o)
	_course_reset()


func is_course() -> bool:
	return not course.is_empty()


func get_boss() -> Node2D:
	return boss if boss != null and is_instance_valid(boss) else null


func _course_reset() -> void:
	finish_local = INF
	checkpoint_local = INF
	arena_local = INF
	finish_node = null
	checkpoint_node = null
	boss = null
	boss_spawned = false
	_c_stage = ""
	_c_peeked = {}
	_cp_spawned = false
	_cp_snap = {}
	_refill = false
	if course.is_empty():
		return
	_c_intro = (course.get("intro", []) as Array).duplicate()
	_c_outro = (course.get("outro", []) as Array).duplicate()
	_c_pool = (course.get("pool", {}) as Dictionary).duplicate()
	var fin := float(course.get("finish", 0.0))
	if course.has("boss"):
		arena_local = -float(course.get("arena_at", 2600.0))
	elif fin > 0.0:
		finish_local = -fin
		if bool(course.get("checkpoint", false)):
			checkpoint_local = -fin * 0.5


## Next pattern of the script (cached until committed so peeking is deterministic).
func _course_peek() -> Dictionary:
	if not _c_peeked.is_empty():
		return _c_peeked
	var q: Array = _c_intro if not _c_intro.is_empty() else (_c_outro if _c_stage == "outro" else [])
	while not q.is_empty():
		if _by_id.has(q[0]):
			_c_peeked = _by_id[q[0]]
			_c_peek_q = true
			return _c_peeked
		q.pop_front()
	_c_peeked = _course_pick_pool()
	_c_peek_q = false
	return _c_peeked


func _course_pick_pool() -> Dictionary:
	var cands: Array = []
	var weights: Array[float] = []
	var total := 0.0
	for relax in 3:
		cands.clear()
		weights.clear()
		total = 0.0
		for id in _c_pool:
			if not _by_id.has(id):
				continue
			var p: Dictionary = _by_id[id]
			if relax < 2 and _recent.has(id):
				continue
			if relax < 1 and _last_hard and p.hard:
				continue
			var w := float(_c_pool[id])
			if p.get("breather", false):
				w *= 2.5 if _last_hard else 0.6
			if w <= 0.0:
				continue
			cands.append(p)
			weights.append(w)
			total += w
		if not cands.is_empty():
			break
	if cands.is_empty():
		return _by_id.get("drops_snake", _lib[0])
	var r := rng.randf() * total
	for i in cands.size():
		r -= weights[i]
		if r <= 0.0:
			return cands[i]
	return cands[cands.size() - 1]


func _course_commit(p: Dictionary) -> void:
	if _c_peek_q:
		_c_peek_q = false
		if not _c_intro.is_empty():
			_c_intro.pop_front()
		elif not _c_outro.is_empty():
			_c_outro.pop_front()
	_c_peeked = {}


func _outro_len() -> float:
	var s := 0.0
	for id in _c_outro:
		if _by_id.has(id):
			var p: Dictionary = _by_id[id]
			s += float(p.height) + _band_gap(p)
	return s


func _spawn_course_band(in_grace: bool) -> void:
	match _c_stage:
		"done":
			_next_y = -1.0e12
			return
		"arena":
			_arena_filler()
			return
	if checkpoint_local < INF and not _cp_spawned and _next_y - CP_BAND_H * 1.2 < checkpoint_local:
		_spawn_checkpoint_band()
		return
	var p := _course_peek()
	var need := float(p.height) + _band_gap(p)
	if arena_local < INF:
		if _next_y - need - ARENA_CLEAR < arena_local:
			_spawn_arena()
			return
	elif finish_local < INF:
		var room := _next_y - finish_local
		if _c_stage == "" and _c_intro.is_empty() and not _c_outro.is_empty() and room <= _outro_len() + 420.0:
			_c_stage = "outro"
			_c_peeked = {}
			p = _course_peek()
			need = float(p.height) + _band_gap(p)
		if room - float(p.height) < 160.0 and (_c_outro.is_empty() or room < 160.0):
			_spawn_finish()
			return
	_course_commit(p)
	var mn := int(p.min_level)
	lvl = clampi(lvl, mn, maxi(mn, int(p.max_level)))
	lf = maxf(lf, clampf(float(lvl) / float(Tuning.MAX_LEVEL), 0.0, 1.0))
	_build_band(p, in_grace and _band_count == 0)


## A column of droplets filling an empty stretch [y0 (bottom) .. y1 (top)] (local).
func _fill_drops(y0: float, y1: float) -> void:
	if y0 - y1 < 160.0:
		return
	var pts := PackedVector2Array()
	var n := int((y0 - y1) / 120.0) + 2
	var ph := rng.randf() * TAU
	for i in n:
		var f := float(i) / float(n - 1)
		pts.append(Vector2(360.0 + sin(f * PI * 2.2 + ph) * 170.0, lerpf(y0, y1, f)))
	_band_drops.clear()
	drop_path(pts, 62.0)
	_flush_drops(false)


func _spawn_checkpoint_band() -> void:
	_cp_spawned = true
	var bottom := _next_y
	var line_y := bottom - CP_BAND_H * 0.5
	checkpoint_local = line_y
	_cur_id = "checkpoint"
	_cur_hint = ""
	var prev := _defer
	_defer = false
	checkpoint_node = add("finish_line", line_y, {"mode": "checkpoint", "side": "left" if rng.randf() < 0.5 else "right"})
	_defer = prev
	_band_drops.clear()
	drop_arc(Vector2(360.0, line_y - 40.0), 150.0, PI * 1.1, PI * 1.9, 7)
	_flush_drops(false)
	_last_hard = false
	_next_y = bottom - CP_BAND_H - maxf(260.0, _speed_estimate() * 1.3)
	# everything needed to replay the rest of the course from here after a checkpoint respawn
	_cp_snap = {
		"next_y": _next_y, "rng": rng.state, "intro": _c_intro.duplicate(), "outro": _c_outro.duplicate(),
		"stage": _c_stage, "band_count": _band_count, "since_heart": _since_heart, "since_multi": _since_multi,
		"seen": _seen.duplicate(), "recent": _recent.duplicate(), "line_y": line_y, "side": checkpoint_node.side,
	}


func _spawn_finish() -> void:
	var y := minf(finish_local, _next_y - 80.0)
	_fill_drops(_next_y - 40.0, y + 140.0)
	finish_local = y
	_cur_id = "finish"
	_cur_hint = ""
	var prev := _defer
	_defer = false
	finish_node = add("finish_line", y, {"mode": "finish"})
	_defer = prev
	# celebration arc beyond the line
	_band_drops.clear()
	drop_arc(Vector2(360.0, y - 260.0), 170.0, PI * 1.05, PI * 1.95, 9)
	_flush_drops(false)
	_c_stage = "done"
	_next_y = -1.0e12


func _spawn_arena() -> void:
	var y := minf(arena_local, _next_y - 120.0)
	_fill_drops(_next_y - 40.0, y + 160.0)
	arena_local = y
	_cur_id = "arena"
	_cur_hint = ""
	var prev := _defer
	_defer = false
	finish_node = add("finish_line", y, {"mode": "arena"})
	_defer = prev
	_c_stage = "arena"
	_next_y = y - 320.0


## Boss fight filler: droplet snakes only (the boss provides every hazard).
func _arena_filler() -> void:
	var h := 640.0
	_fill_drops(_next_y, _next_y - h)
	_band_count += 1
	_next_y -= h + 300.0


func _update_course(top_local: float, view_h: float) -> void:
	if _c_stage == "arena" and not boss_spawned and arena_local > top_local + 60.0:
		boss_spawned = true
		_cur_id = "boss"
		_cur_hint = ""
		var prev := _defer
		_defer = false
		boss = add("boss", top_local, {"world": str(course.get("boss", "w1")), "hp": int(course.get("boss_hp", 12))})
		_defer = prev
		_layer.move_child(boss, -1)
		if finish_node != null and is_instance_valid(finish_node) and "fade_after" in finish_node:
			finish_node.fade_after = 3.0   # arena marker fades once the boss has made its entrance
	if boss != null:
		if not is_instance_valid(boss):
			boss = null
		else:
			boss.anchor(top_local, view_h)
			if boss.is_done():
				var bi := _active.find(boss)
				if bi >= 0:
					_recycle(bi)
				boss = null


## Checkpoint respawn: clear everything and replay the course from the checkpoint line (same seed state, so
## the same patterns come back). Returns the local y of the checkpoint line, or INF when there is none.
func rewind_to_checkpoint() -> float:
	if _cp_snap.is_empty():
		return INF
	for i in range(_active.size() - 1, -1, -1):
		_recycle(i)
	for e in _pending:
		var po: Node2D = e[0]
		if not _pool.has(po.kind):
			_pool[po.kind] = []
		(_pool[po.kind] as Array).append(po)
	_pending.clear()
	_bands.clear()
	_recent.clear()
	_last_hard = false
	current_event = ""
	chaser = null
	_gauntlet.clear()
	_gold_left = 0
	_chest_bottom = INF
	if droplets != null:
		droplets.clear()
	var sn := _cp_snap
	_next_y = float(sn.next_y)
	rng.state = int(sn.rng)
	_c_intro = (sn.intro as Array).duplicate()
	_c_outro = (sn.outro as Array).duplicate()
	_c_stage = str(sn.stage)
	_c_peeked = {}
	_band_count = int(sn.band_count)
	_since_heart = float(sn.since_heart)
	_since_multi = float(sn.since_multi)
	_seen = (sn.seen as Dictionary).duplicate()
	_recent.assign(sn.recent as Array)
	finish_node = null
	if float(course.get("finish", 0.0)) > 0.0:
		finish_local = -float(course.finish)
	var line_y := float(sn.line_y)
	checkpoint_local = line_y
	_cur_id = "checkpoint"
	var prev := _defer
	_defer = false
	checkpoint_node = add("finish_line", line_y, {"mode": "checkpoint", "active": true, "side": str(sn.side)})
	_defer = prev
	_refill = true
	return line_y
