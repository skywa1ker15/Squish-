extends Node
## v1.2 in-run power-ups (docs/V12.md §2) + small in-run micro goals.
##
## State: every power-up id has its own timer; different ids stack freely, picking up an active id refreshes it
## to its full (upgraded) duration (shield: its hit count is topped up). `tick(dt)` advances the timers and emits
## `ending(id)` WARN seconds before the end (blink / flicker / sound cue) and `ended(id)` at the end.
## Works standalone (tests drive activate / tick / is_active); `bind(game)` wires the gameplay effects:
##   magnet   droplets inside `radius` of each blob are pulled in (DropletField.magnet_pull)
##   shield   absorbs N hits (1, +1 at upgrade 3 and 5), each with a break moment; ends when used up / timed out
##   double   RunState.pw_mult = 2 (score gains, distance bonus, droplet points / energy / coins)
##   giant    blob x1.6 (Blob.set_size_mult), touched hazards are smashed (obstacle.smash), immune while giant
##   ghost    blobs ignore solids (Blob.set_ghost), hazards can't hurt; lingers while still inside a solid
##   slowtime world (scroll + obstacle clocks) at x0.6 via `world_scale`; the blob keeps full speed
## Everything ends cleanly on death (`end_all`), pausing freezes it (the game stops ticking).

signal started(id: String)
signal ended(id: String)
signal ending(id: String)              ## the power-up ends in Tuning.POWERUP_WARN seconds
signal refreshed(id: String)           ## picked up again while active (timer refilled)
signal shield_absorbed(hits_left: int)
signal goal_started(text: String)
signal goal_completed(text: String)
signal goal_failed(text: String)

const IDS: Array[String] = ["magnet", "shield", "double", "giant", "ghost", "slowtime"]
const DEFS := {
	"magnet": {"name": "MAGNET", "desc": "Droplets fly to you", "duration": 8.0, "color": Color("ff5470"),
		"radius": 220.0, "sfx": "magnet_on", "fallback": "charge"},
	"shield": {"name": "SHIELD", "desc": "Blocks a hit", "duration": 15.0, "color": Color("45a8ff"),
		"hits": 1, "sfx": "shield_up", "fallback": "safe_zone"},
	"double": {"name": "DOUBLE", "desc": "x2 score & droplets", "duration": 10.0, "color": Color("ffb82e"),
		"mult": 2.0, "sfx": "powerup_pickup", "fallback": "collect_multi"},
	"giant": {"name": "GIANT", "desc": "Smash through hazards", "duration": 6.0, "color": Color("5fd146"),
		"size": 1.6, "sfx": "giant_on", "fallback": "fever_start"},
	"ghost": {"name": "GHOST", "desc": "Phase through walls", "duration": 5.0, "color": Color("a184ff"),
		"sfx": "ghost_on", "fallback": "whoosh"},
	"slowtime": {"name": "SLOW-MO", "desc": "The world slows down", "duration": 6.0, "color": Color("22c7c0"),
		"world_scale": 0.6, "sfx": "slowtime_on", "fallback": "stretch"},
}
const MAX_LEVEL := 5
const GHOST_HOLD_MAX := 1.5            ## ghost lingers at most this long while a blob is still inside a solid
const GHOST_EXIT_INVULN := 0.6
const SHIELD_INVULN := 1.0             ## grace after the shield pops (so the same hazard can't hit right away)
const SHIELD_KNOCKBACK := 420.0

# --- micro goals: small optional objectives that pay fever charge (one at a time, never during fever)
const GOALS := [
	{"id": "gold3", "text": "Grab 3 golden drops", "stat": "rares", "target": 3, "time": 28.0, "min_level": 0},
	{"id": "near2", "text": "2 near misses in 5 s", "stat": "near_misses", "target": 2, "window": 5.0, "time": 30.0, "min_level": 1},
	{"id": "combo15", "text": "Reach a x15 combo", "stat": "combo", "target": 15, "time": 25.0, "absolute": true, "min_level": 0},
	{"id": "drops25", "text": "Collect 25 droplets", "stat": "droplets", "target": 25, "time": 22.0, "min_level": 0},
	{"id": "squeeze2", "text": "Squeeze through 2 gaps", "stat": "squeeze_passes", "target": 2, "time": 35.0, "min_level": 2},
	{"id": "perfect1", "text": "Get a PERFECT squeeze", "stat": "perfects", "target": 1, "time": 35.0, "min_level": 2},
]
const GOAL_FIRST := 12.0
const GOAL_GAP := Vector2(9.0, 15.0)   ## seconds between goals (random range)
const GOAL_FEVER := 38.0               ## fever charge reward
const GOAL_POINTS := 150

var game = null                        ## bound game screen (untyped: duck-typed access), null = state only
var levels := {}                       ## id -> upgrade level used for the current activation
var shield_hits_left := 0
var world_scale := 1.0                 ## smoothed world-speed factor (slowtime); the game multiplies scroll + world dt
var activations := 0                   ## power-ups activated (this run)
var goals_enabled := true

var _left := {}                        ## id -> seconds left
var _dur := {}                         ## id -> full duration of the current activation
var _warned := {}
var _ghost_hold := 0.0
var _t := 0.0
# goals
var goal: Dictionary = {}              ## active goal: def + {"base", "progress", "left", "stamps"}
var _goal_next := GOAL_FIRST
var _goal_rng := RandomNumberGenerator.new()
var _goal_last := ""
var _goal_prev_stat := 0


func _init() -> void:
	_goal_rng.seed = 0x6007


## Upgraded duration: base x (1 + 0.15 * level), level 0..5.
static func duration(id: String, level: int) -> float:
	var d: Dictionary = DEFS.get(id, {})
	return float(d.get("duration", 0.0)) * (1.0 + 0.15 * float(clampi(level, 0, MAX_LEVEL)))


## Shield hit count: 1, +1 at upgrade level 3 and 5.
static func shield_hits(level: int) -> int:
	return 1 + (1 if level >= 3 else 0) + (1 if level >= 5 else 0)


## Upgrade level from the meta layer (Progress.powerup_level, agent C), 0 when not available.
static func upgrade_level(id: String) -> int:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var pr := (ml as SceneTree).root.get_node_or_null("Progress")
		if pr != null and pr.has_method("powerup_level"):
			var v: Variant = pr.call("powerup_level", id)
			if v is int or v is float:
				return clampi(int(v), 0, MAX_LEVEL)
	return 0


static func color_of(id: String) -> Color:
	return (DEFS.get(id, {}) as Dictionary).get("color", Color.WHITE)


static func name_of(id: String) -> String:
	return str((DEFS.get(id, {}) as Dictionary).get("name", id.to_upper()))


func bind(p_game: Object) -> void:
	game = p_game
	if game != null and "run_seed" in game:
		_goal_rng.seed = int(game.run_seed) * 13 + 5


# ====================================================================== state

## Starts (or refreshes) a power-up. level < 0 = read the upgrade level. Returns true when it newly started.
func activate(id: String, level: int = -1) -> bool:
	if not DEFS.has(id):
		return false
	if level < 0:
		level = upgrade_level(id)
	level = clampi(level, 0, MAX_LEVEL)
	var dur := duration(id, level)
	var was := is_active(id)
	levels[id] = level
	_dur[id] = maxf(dur, float(_left.get(id, 0.0)))
	_left[id] = maxf(dur, float(_left.get(id, 0.0)))
	_warned[id] = false
	activations += 1
	if id == "shield":
		shield_hits_left = maxi(shield_hits_left, shield_hits(level))
	if id == "ghost":
		_ghost_hold = 0.0
	if was:
		refreshed.emit(id)
		_on_refresh(id)
	else:
		started.emit(id)
		_on_start(id)
	return not was


func is_active(id: String) -> bool:
	return _left.has(id)


func any_active() -> bool:
	return not _left.is_empty()


func time_left(id: String) -> float:
	return float(_left.get(id, 0.0))


## Full duration of the current activation (for HUD rings).
func duration_of(id: String) -> float:
	return float(_dur.get(id, 0.0))


func fraction_left(id: String) -> float:
	var d := duration_of(id)
	return clampf(time_left(id) / d, 0.0, 1.0) if d > 0.0 else 0.0


func is_ending(id: String) -> bool:
	return is_active(id) and time_left(id) <= Tuning.POWERUP_WARN


## Active ids in activation order.
func active_ids() -> Array[String]:
	var out: Array[String] = []
	for k in _left:
		out.append(str(k))
	return out


## Advance the timers (game time). Emits ending / ended.
func tick(dt: float) -> void:
	if dt <= 0.0:
		return
	_t += dt
	for id in active_ids():
		var left := float(_left[id]) - dt
		if id == "ghost" and left <= 0.0 and _ghost_blocked():
			_ghost_hold += dt
			if _ghost_hold < GHOST_HOLD_MAX:
				left = 0.001          # still inside a wall: stay ghostly a little longer
		_left[id] = maxf(left, 0.0)
		if not bool(_warned.get(id, false)) and left <= Tuning.POWERUP_WARN and float(_dur.get(id, 0.0)) > Tuning.POWERUP_WARN + 0.5:
			_warned[id] = true
			ending.emit(id)
			_on_warn(id)
		if left <= 0.0:
			end(id)
	var target := float(DEFS.slowtime.world_scale) if is_active("slowtime") else 1.0
	# ease out of slow-mo during the last half second so the speed-up is never a jolt
	if is_active("slowtime") and time_left("slowtime") < 0.6:
		target = lerpf(1.0, target, time_left("slowtime") / 0.6)
	world_scale = move_toward(world_scale, target, dt * 2.2)


## Ends one power-up now (emits ended).
func end(id: String, silent: bool = false) -> void:
	if not _left.has(id):
		return
	_left.erase(id)
	_dur.erase(id)
	_warned.erase(id)
	if id == "shield":
		shield_hits_left = 0
	_on_end(id, silent)
	ended.emit(id)


## Ends everything (death / results / restart). No sounds.
func end_all() -> void:
	for id in active_ids():
		end(id, true)
	world_scale = 1.0
	_goal_clear()
	_reset_blobs()


## Shield: consume one hit. Returns true if a hit was absorbed (state only; see absorb_hit for the game hook).
func use_shield() -> bool:
	if not is_active("shield") or shield_hits_left <= 0:
		return false
	shield_hits_left -= 1
	shield_absorbed.emit(shield_hits_left)
	if shield_hits_left <= 0:
		end("shield")
	return true


## Score multiplier contributed by "double".
func score_mult() -> float:
	return float(DEFS.double.mult) if is_active("double") else 1.0


func size_mult() -> float:
	return float(DEFS.giant.size) if is_active("giant") else 1.0


func magnet_radius() -> float:
	return float(DEFS.magnet.radius) if is_active("magnet") else 0.0


# ====================================================================== game hooks

## Per-frame effects (game calls this while running, after the blobs stepped and before droplets update).
func update(dt: float) -> void:
	tick(dt)
	if game == null:
		return
	var run = game.run
	if run != null:
		run.pw_mult = score_mult()
	_apply_blob_states()
	_update_effects(dt)
	_update_goals(dt)


## A blob touched a hazard. Returns true when the touch is handled here (giant smashes it, ghost ignores it).
func hazard_touch(o: Object, p: Vector2, b: Object) -> bool:
	if is_active("ghost"):
		return true
	if is_active("giant"):
		if game != null and o != null and is_instance_valid(o) and o.has_method("smash"):
			if bool(game.call("_smash", o, p, b)):
				_stomp(p)
		return true
	return false


## A hit is about to be applied (not already immune). Returns true when a power-up absorbs it.
## respawn: crushed / fell behind (the game still respawns the blob, without damage when absorbed).
func absorb_hit(b: Object, pos: Vector2, normal: Vector2, respawn: bool) -> bool:
	if respawn and (is_active("giant") or is_active("ghost")):
		return true
	if not use_shield():
		return false
	_shield_break(b, pos, normal, respawn)
	return true


## Near misses aren't paid while hazards can't hurt you.
func blocks_near_miss() -> bool:
	return is_active("ghost") or is_active("giant")


## Giant breaks breakable solids (jelly walls) on contact.
func smashes_breakables() -> bool:
	return is_active("giant")


## Pickup bubble collected (PowerupField.collected).
func on_pickup(id: String, pos: Vector2, blob: Object) -> void:
	if game != null and str(game.state) != "running":
		return
	activate(id)
	if game == null:
		return
	var run = game.run
	if run != null:
		run.powerups += 1
	_track("powerup")
	var col := color_of(id)
	_sfx("powerup_pickup", "collect_multi", 1.0, -1.0)
	var d: Dictionary = DEFS[id]
	_sfx(str(d.sfx), str(d.fallback), 0.8 if id == "giant" else 1.0, -2.0)
	Audio.haptic("medium")
	var fx = game.fx
	if fx.has_method("powerup_pickup"):
		fx.call("powerup_pickup", pos, col)
	else:
		fx.ring(pos, col.lightened(0.35), 150.0, 10.0, 0.45)
		fx.burst(pos, col.lightened(0.25), int(game.call("_qn", 16)), 340.0, 8.0, "star", 0.0, 0.55)
	game.overlay.flash(Color(col, 0.22), 0.25)
	game.camera.punch(0.03)
	if blob != null and is_instance_valid(blob) and blob.has_method("gulp"):
		blob.call("gulp", 1.8)
	game.call("_react", "celebrate")
	var ph = game.get("pw_hud")
	if ph != null and is_instance_valid(ph) and ph.has_method("pickup_popup"):
		ph.call("pickup_popup", id, pos)


# ====================================================================== effects

func _on_start(id: String) -> void:
	if game == null:
		return
	match id:
		"giant":
			game.camera.punch(0.055)
			game.camera.add_trauma(0.32)
			if game.fx.has_method("giant_stomp"):
				game.fx.call("giant_stomp", game.player.center())
		"ghost":
			game.overlay.flash(Color(0.75, 0.7, 1.0, 0.25), 0.3)
		"slowtime":
			game.overlay.flash(Color(0.55, 0.95, 0.95, 0.25), 0.35)
			if Audio.has_method("duck_music"):
				Audio.call("duck_music", -4.0, 0.6)
		"shield":
			Audio.haptic("success")
	_apply_blob_states()


func _on_refresh(id: String) -> void:
	if game == null:
		return
	if id == "shield":
		_sfx("shield_up", "safe_zone", 1.1, -3.0)
	_apply_blob_states()


func _on_warn(id: String) -> void:
	if game == null:
		return
	_sfx("powerup_warn", "countdown", 1.15, -10.0)
	Audio.haptic("tick")
	if id == "ghost":
		for bl in _all_blobs():
			bl.set("ghost_flicker", true)


func _on_end(id: String, silent: bool) -> void:
	if game == null:
		return
	match id:
		"double":
			if game.run != null:
				game.run.pw_mult = 1.0
		"ghost":
			if game.run != null and not silent:
				game.run.invuln = maxf(float(game.run.invuln), GHOST_EXIT_INVULN)
		"giant":
			if game.run != null and not silent:
				game.run.invuln = maxf(float(game.run.invuln), 0.4)
	_apply_blob_states()
	if not silent:
		_sfx("powerup_end", "unsqueeze", 1.0, -5.0)
		Audio.haptic("light")


func _apply_blob_states() -> void:
	if game == null:
		return
	var sm := size_mult()
	var punch := true
	if is_active("giant") and is_ending("giant"):
		# about to shrink: the body throbs between sizes
		sm = 1.6 if fmod(time_left("giant"), 0.32) > 0.16 else 1.42
		punch = false
	var ghost := is_active("ghost")
	var shield := is_active("shield")
	if shield and is_ending("shield"):
		shield = fmod(time_left("shield"), 0.24) > 0.1
	for bl in _all_blobs():
		if bl.has_method("set_size_mult"):
			bl.call("set_size_mult", sm, punch)
		if bl.has_method("set_ghost") and bool(bl.call("is_ghost")) != ghost:
			bl.call("set_ghost", ghost)
		if bl.has_method("set_shield"):
			bl.call("set_shield", shield)


func _reset_blobs() -> void:
	if game == null:
		return
	if game.run != null:
		game.run.pw_mult = 1.0
	for bl in _all_blobs():
		if bl.has_method("set_size_mult"):
			bl.call("set_size_mult", 1.0)
		if bl.has_method("set_ghost"):
			bl.call("set_ghost", false)
		if bl.has_method("set_shield"):
			bl.call("set_shield", false)


func _all_blobs() -> Array:
	if game == null or game.player == null:
		return []
	return [game.player.a, game.player.b]


func _live_blobs() -> Array:
	if game == null or game.player == null:
		return []
	return game.player.get_blobs()


func _update_effects(_dt: float) -> void:
	var fx = game.fx
	var blobs := _live_blobs()
	if is_active("magnet"):
		var r := magnet_radius()
		var flick := is_ending("magnet") and fmod(time_left("magnet"), 0.24) < 0.1
		for bl in blobs:
			if game.droplets != null and game.droplets.has_method("magnet_pull"):
				game.droplets.call("magnet_pull", bl.center, r, _dt)
			if not flick and fx.has_method("magnet_field"):
				fx.call("magnet_field", bl.center, r)
	if is_active("shield") and fx.has_method("shield_bubble"):
		var s := 1.0 if not is_ending("shield") else (0.35 + 0.65 * float(fmod(time_left("shield"), 0.24) > 0.1))
		for bl in blobs:
			fx.call("shield_bubble", bl.center, float(bl.radius) * 1.45, s * minf(1.0, 0.55 + 0.25 * shield_hits_left))
	if is_active("ghost") and fx.has_method("ghost_trail"):
		for bl in blobs:
			fx.call("ghost_trail", bl.center, color_of("ghost"))
	# slowtime: cool desaturated screen tint through the existing slow-motion overlay channel
	var slow_vis := clampf((1.0 - world_scale) / (1.0 - float(DEFS.slowtime.world_scale)), 0.0, 1.0)
	var ts_part := clampf((1.0 - Engine.time_scale) / (1.0 - Tuning.SLOWMO_SCALE), 0.0, 1.0)
	if slow_vis > 0.0 or _slow_sent > 0.0:
		var v := maxf(slow_vis * 0.55, ts_part)
		if absf(v - _slow_sent) > 0.005 or (v == 0.0 and _slow_sent != 0.0):
			_slow_sent = v
			game.overlay.set_slowmo(v)


var _slow_sent := 0.0


func _ghost_blocked() -> bool:
	if game == null or game.cw == null:
		return false
	for bl in _live_blobs():
		if bl.has_method("solid_overlap") and float(bl.call("solid_overlap", game.cw)) > 0.0:
			return true
	return false


func _stomp(p: Vector2) -> void:
	game.camera.add_trauma(0.22)
	if game.fx.has_method("giant_stomp"):
		game.fx.call("giant_stomp", p)
	else:
		game.fx.ring(p, color_of("giant").lightened(0.3), 120.0, 9.0, 0.35)
	Audio.haptic("medium")


func _shield_break(b: Object, pos: Vector2, normal: Vector2, respawn: bool) -> void:
	if game == null:
		return
	var run = game.run
	if run != null:
		run.invuln = maxf(float(run.invuln), SHIELD_INVULN)
	var col := color_of("shield")
	_sfx("shield_break", "smash", 1.15, -1.0)
	Audio.haptic("heavy")
	var c: Vector2 = b.center if (b != null and is_instance_valid(b)) else pos
	var fx = game.fx
	fx.ring(c, col.lightened(0.45), 150.0, 12.0, 0.4)
	fx.ring(c, Color(1, 1, 1, 0.9), 95.0, 6.0, 0.25)
	fx.burst(c, col.lightened(0.5), int(game.call("_qn", 18)), 420.0, 9.0, "star", 300.0, 0.6)
	game.overlay.flash(Color(0.6, 0.85, 1.0, 0.3), 0.22)
	game.camera.add_trauma(0.4)
	game.camera.punch(0.03)
	game.call("slowmo", 0.35, 0.14)
	if not respawn and b != null and is_instance_valid(b) and b.has_method("apply_impulse"):
		var n := normal.normalized() if normal != Vector2.ZERO else Vector2.DOWN
		b.call("apply_impulse", n * SHIELD_KNOCKBACK)
	var left := shield_hits_left
	var hud = game.hud
	if hud != null:
		hud.popup(c + Vector2(0, -80), "BLOCKED!", ("%d left" % left) if left > 0 else "", col)
	game.call("_react", "relief")


func _sfx(id: String, fallback: String, pitch: float = 1.0, vol: float = 0.0) -> void:
	if Audio.has_sfx(id):
		Audio.play_sfx(id, pitch, vol)
	elif fallback != "":
		Audio.play_sfx(fallback, pitch, vol)


func _track(ev: String) -> void:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var pr := (ml as SceneTree).root.get_node_or_null("Progress")
		if pr != null and pr.has_method("track"):
			pr.call("track", ev)


# ====================================================================== micro goals

func _stat(name: String) -> int:
	var run = game.run
	if run == null or not (name in run):
		return 0
	return int(run.get(name))


func _update_goals(dt: float) -> void:
	var run = game.run
	if not goals_enabled or run == null or str(game.state) != "running":
		return
	if goal.is_empty():
		_goal_next -= dt
		if _goal_next <= 0.0 and not run.fever_active():
			_goal_start()
		return
	goal.left = float(goal.left) - dt
	var cur := _stat(str(goal.stat))
	var prog := 0
	if bool(goal.get("absolute", false)):
		prog = cur
	elif goal.has("window"):
		var stamps: Array = goal.stamps
		if cur > _goal_prev_stat:
			for i in cur - _goal_prev_stat:
				stamps.append(_t)
		while not stamps.is_empty() and _t - float(stamps[0]) > float(goal.window):
			stamps.pop_front()
		prog = stamps.size()
	else:
		prog = cur - int(goal.base)
	_goal_prev_stat = cur
	goal.progress = clampi(prog, 0, int(goal.target))
	if int(goal.progress) >= int(goal.target):
		_goal_complete()
	elif float(goal.left) <= 0.0:
		var txt := str(goal.text)
		_goal_clear()
		goal_failed.emit(txt)


func _goal_start() -> void:
	var lvl := float(game.run.level())
	var cands: Array = []
	for g in GOALS:
		if str(g.id) != _goal_last and lvl >= float(g.min_level):
			cands.append(g)
	if cands.is_empty():
		_goal_next = 5.0
		return
	var g: Dictionary = (cands[_goal_rng.randi() % cands.size()] as Dictionary).duplicate(true)
	# absolute goals must still be a challenge from where the player stands
	if bool(g.get("absolute", false)) and _stat(str(g.stat)) >= int(g.target) - 3:
		g.target = _stat(str(g.stat)) + 8
		g.text = "Reach a x%d combo" % int(g.target)
	g["base"] = _stat(str(g.stat))
	g["progress"] = 0
	g["left"] = float(g.time)
	g["stamps"] = []
	_goal_prev_stat = int(g.base)
	goal = g
	_goal_last = str(g.id)
	goal_started.emit(str(g.text))


func _goal_complete() -> void:
	var run = game.run
	var txt := str(goal.text)
	_goal_clear()
	run.goals_done += 1
	var pts := float(GOAL_POINTS) * float(run.gain_mult())
	run.bonus_points += pts
	var full: bool = run.add_fever(GOAL_FEVER)
	_track("micro_goal")
	_sfx("goal_complete", "reward", 1.0, -3.0)
	Audio.haptic("success")
	goal_completed.emit(txt)
	var c: Vector2 = game.player.center()
	game.hud.popup(c + Vector2(0, -110), "GOAL!", "+%d" % int(round(pts)), Color("ff9f1c"))
	game.hud.pop_score()
	game.fx.celebrate(c, 1)
	if full:
		game.call("start_fever")


func _goal_clear() -> void:
	goal = {}
	_goal_next = _goal_rng.randf_range(GOAL_GAP.x, GOAL_GAP.y)


## 0..1 time left of the active goal (HUD).
func goal_time01() -> float:
	if goal.is_empty():
		return 0.0
	return clampf(float(goal.left) / maxf(float(goal.time), 0.01), 0.0, 1.0)
