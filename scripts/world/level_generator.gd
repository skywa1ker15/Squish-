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
}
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


func _init() -> void:
	_layer = Node2D.new()
	_layer.name = "Obstacles"
	add_child(_layer)
	_patterns = Patterns.new()
	_lib = _patterns.library()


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
	rng.seed = p_seed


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
	if not _started:
		_started = true
		_next_y = top_local + view.size.y * 0.5
		_spawn_band(true)
	var guard := 0
	while _next_y > top_local - view.size.y * AHEAD_SCREENS and guard < 12:
		_spawn_band(in_grace)
		guard += 1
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
		if o.on_screen and (o.kind == "bouncer" or o.kind == "safe_bubble"):
			o.observe_blobs(blobs)


func get_obstacles() -> Array:
	return _active


## Active band descriptors {id, top, bottom, hint, first} (local y, top < bottom).
func get_bands() -> Array:
	return _bands


func reset() -> void:
	for i in range(_active.size() - 1, -1, -1):
		_recycle(i)
	_bands.clear()
	_recent.clear()
	_seen.clear()
	_last_hard = false
	_started = false
	_next_y = 0.0
	_time = 0.0
	_since_heart = 0.0
	_since_multi = 0.0
	_band_count = 0
	hp_missing = false
	if droplets != null:
		droplets.clear()


# ---------------------------------------------------------------------------------------------------------------
# Pattern API (used by patterns.gd)
# ---------------------------------------------------------------------------------------------------------------

## Spawn an obstacle of `kind` centred at local y with params. Returns the node.
func add(kind: String, y: float, params: Dictionary) -> Node2D:
	var o: Node2D = _take(kind)
	o.position = Vector2(0, y)
	o.prepare(kind, rng.randi(), _cur_id, _cur_hint)
	if modifier == "bouncy":
		o.solid_bounce = 0.85
	if modifier == "magnet_storm":
		o.strength_mult = 1.45
	o.setup(params, style, _difficulty)
	_layer.add_child(o)
	_active.append(o)
	return o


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
	var scr: GDScript = KIND_SCRIPTS.get(kind, KIND_SCRIPTS["block"])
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


func _speed_estimate() -> float:
	var formula := minf(Tuning.SCROLL_MAX, Tuning.SCROLL_BASE + Tuning.SCROLL_PER_LEVEL * _difficulty)
	return maxf(_scroll_speed, formula)


func _spawn_band(in_grace: bool) -> void:
	lvl = int(floor(_difficulty))
	lf = clampf(_difficulty / float(Tuning.MAX_LEVEL), 0.0, 1.0)
	var p := _choose(in_grace)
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
	var gap := maxf(130.0, _speed_estimate() * Tuning.MIN_REACTION_TIME + 30.0)
	if p.hard:
		gap += 60.0
	gap += float(p.get("gap_extra", 0.0))
	_next_y = bottom - h - gap


func _choose(in_grace: bool) -> Dictionary:
	var cands: Array = []
	var weights: Array[float] = []
	var total := 0.0
	for relax in 3:
		cands.clear()
		weights.clear()
		total = 0.0
		for p in _lib:
			if in_grace and not p.grace:
				continue
			if not in_grace and p.get("grace_only", false):
				continue
			if lvl < int(p.min_level) or lvl > int(p.max_level):
				continue
			if relax < 2 and _recent.has(p.id):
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
