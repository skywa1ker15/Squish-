extends Node
## Adventure run director (owner: adventure agent). Created by game.gd when mode == "adventure"
## (Router.goto("game", {"mode": "adventure", "level_id": "w1_3"})) and hooked in with a handful of marked lines.
## Owns everything level-specific so game.gd stays the endless game loop:
##   - hands the level script to the generator (world.set_course) and sets the background variant / weather
##   - difficulty + scroll multiplier (interpolated over the course; the boss arena scrolls slower)
##   - scripted run events at progress fractions (random events / zones are off in adventure)
##   - checkpoint line (levels >= 5): crossing raises the flag; the first death after it respawns there once
##     (boss levels: one "second wind" refill of the hearts instead)
##   - finish line crossing / boss defeat -> level clear (stars, rewards, Progress.track) -> results
##   - boss signals -> FX / audio / HUD; the HUD child (adventure_hud.gd) draws progress, objectives, boss HP.

const AD := preload("res://scripts/adventure/adventure_data.gd")
const AdventureHud := preload("res://scripts/adventure/adventure_hud.gd")
const Art := preload("res://scripts/game/game_art.gd")

const BOSS_SCROLL := 0.42          ## scroll multiplier while the boss fight runs
const FINISH_RESULTS_DELAY := 1.9  ## real seconds from the finish line to the results panel
const BOSS_HIT_POINTS := 150.0

var game: Node = null
var level_id := ""
var lv: Dictionary = {}
var spec: Dictionary = {}
var hud_node: Control = null
var finished := false
var cp_passed := false
var cp_used := false
var boss_time := 0.0
var boss_defeated := false
var outcome: Dictionary = {}       ## the decorated adventure result (after decorate_run)

var _cp_droplets := 0
var _events_fired: Dictionary = {}
var _boss: Node2D = null
var _finish_delay := -1.0
var _scroll_k := 1.0
var _cores_hinted := false


func attach(g: Node) -> void:
	game = g
	level_id = str(g.params.get("level_id", "w1_1"))
	if not AD.has_level(level_id):
		level_id = "w1_1"
	lv = AD.level(level_id)
	spec = AD.course_spec(level_id)
	g.world.set_course(spec)
	var bg: Object = g.background
	if bg != null and bg.has_method("set_variant"):
		bg.call("set_variant", int(lv.variant))
	if bg != null and bg.has_method("set_weather"):
		bg.call("set_weather", str(lv.weather))
	g._best_announced = true        # no "NEW BEST" banners against the endless best
	g._next_event_t = -1.0
	hud_node = AdventureHud.new()
	hud_node.name = "AdventureHud"
	hud_node.director = self
	g.hud.add_child(hud_node)
	var res: Object = g.results
	if res != null and res.has_signal("next_pressed"):
		res.connect("next_pressed", _on_next)
	if res != null and res.has_signal("map_pressed"):
		res.connect("map_pressed", _on_map)
	var p := AD.progress()
	p["last"] = level_id
	Save.mark_dirty()


# ============================================================================================ queries

func ref_y() -> float:
	return float(game.view.y) * AD.SCROLL_REF_Y


func is_boss_level() -> bool:
	return bool(lv.get("boss", false))


func get_boss() -> Node2D:
	return _boss if _boss != null and is_instance_valid(_boss) else null


## Course progress 0..1 (boss levels: approach = first half, boss HP = second half).
func progress() -> float:
	if game == null:
		return 0.0
	var w: Object = game.world
	if is_boss_level():
		if boss_defeated:
			return 1.0
		var b := get_boss()
		if b != null:
			return 0.5 + 0.5 * (1.0 - float(b.hp01()))
		if bool(w.boss_spawned):
			return 0.5
		return 0.5 * clampf(float(game.scroll) / maxf(1.0, ref_y() - float(w.arena_local)), 0.0, 1.0)
	if finished:
		return 1.0
	return clampf(float(game.scroll) / maxf(1.0, ref_y() - float(w.finish_local)), 0.0, 1.0)


## Checkpoint position on the progress track (0..1), or -1.
func checkpoint_frac() -> float:
	if not bool(lv.get("checkpoint", false)) or is_boss_level():
		return -1.0
	var w: Object = game.world
	var cl := float(w.checkpoint_local)
	if cl == INF:
		return -1.0
	return clampf((ref_y() - cl) / maxf(1.0, ref_y() - float(w.finish_local)), 0.0, 1.0)


func difficulty() -> float:
	var d: Array = lv.get("diff", [0.0, 1.0])
	var f := progress()
	if is_boss_level():
		f = minf(1.0, f * 2.0)
	return lerpf(float(d[0]), float(d[1]), f)


func scroll_mult() -> float:
	return _scroll_k


## Live objective stats (also the evaluation input at the end).
func live_stats(fin: bool = false) -> Dictionary:
	var r: Object = game.run
	return {
		"finished": fin, "droplets": int(r.droplets), "hits": int(r.hits), "near_misses": int(r.near_misses),
		"perfects": int(r.perfects), "best_combo": int(r.best_combo), "smashes": int(r.smashes), "rares": int(r.rares),
		"squeezes": int(r.squeeze_passes), "time": boss_time,
	}


# ============================================================================================ per frame

func tick(dt: float) -> void:
	if game == null:
		return
	game._next_event_t = -1.0       # no random events in adventure
	var w: Object = game.world
	var prog := progress()
	# scripted events
	var evs: Array = lv.get("events", [])
	for i in evs.size():
		var e: Array = evs[i]
		if not _events_fired.has(i) and prog >= float(e[0]) and str(game.event_state) == "idle":
			_events_fired[i] = true
			game.announce_event(str(e[1]))
	# checkpoint
	var bl_y: float = game.player.a.center.y
	var cpn: Node2D = w.checkpoint_node
	if not cp_passed and cpn != null and is_instance_valid(cpn) and float(w.checkpoint_local) + float(game.scroll) >= bl_y:
		cp_passed = true
		_cp_droplets = int(game.run.droplets)
		if cpn.has_method("activate"):
			cpn.call("activate")
		game.hud.banner("CHECKPOINT!", "", Art.C_MINT, "milestone")
		_sfx("checkpoint", "milestone")
		Audio.haptic("light")
		game.fx.ring(Vector2(game.view.x * 0.5, bl_y), Art.C_MINT, 160.0, 8.0, 0.5)
	# finish line
	var fin: Node2D = w.finish_node
	if not finished and not is_boss_level() and fin != null and is_instance_valid(fin) \
			and float(w.finish_local) + float(game.scroll) >= bl_y:
		_finish()
	# boss
	var b: Node2D = w.get_boss()
	if b != null and b != _boss:
		_hook_boss(b)
	var target := 1.0
	if _boss != null and is_instance_valid(_boss) and not boss_defeated:
		boss_time += dt
		target = BOSS_SCROLL
	elif bool(w.boss_spawned) and not boss_defeated:
		target = BOSS_SCROLL
	_scroll_k = move_toward(_scroll_k, target, dt * 0.6)
	if boss_defeated and not finished:
		_finish_delay -= dt
		if _finish_delay <= 0.0:
			_finish()


# ============================================================================================ checkpoint

## Called by game._hit when the last heart is lost. Returns true when the run continues.
func try_checkpoint_respawn() -> bool:
	if cp_used or finished or game == null:
		return false
	var g := game
	if is_boss_level():
		if not bool(g.world.boss_spawned) or boss_defeated:
			return false
		cp_used = true
		_restore_hp()
		g.hud.banner("SECOND WIND!", "Hearts refilled", Art.C_MINT, "best")
		_sfx("checkpoint", "reward")
		g.fx.ring(g.player.a.center, Art.C_MINT, 180.0, 10.0, 0.6)
		return true
	if not cp_passed:
		return false
	var line: float = g.world.rewind_to_checkpoint()
	if line == INF:
		return false
	cp_used = true
	g.scroll = g.view.y * 0.82 - line
	g.world.position.y = g.scroll
	g.run.droplets = _cp_droplets
	if str(g.event_state) != "idle":
		g.event_state = "idle"
		g.event_id = ""
		g.run.score_boost = 1.0
		g.hud.event_end()
	_restore_hp()
	g._ramp = 0.0
	(g._crush_t as Array).fill(0.0)
	var p := Vector2(g.view.x * 0.5, g.view.y * AD.SCROLL_REF_Y)
	g.player.respawn_at(p)
	g.trail.clear()
	g.world.update_world(0.0, g.scroll, 0.0, difficulty(), g._view_rect(), false)
	g.hud.banner("CHECKPOINT!", "Back to the flag", Art.C_MINT, "milestone")
	_sfx("checkpoint", "spawn")
	g.fx.ring(p, Color.WHITE, 140.0, 8.0, 0.5)
	g.fx.burst(p, g.player.a.get_base_color().lightened(0.3), 12, 240.0, 7.0, "star", 0.0, 0.5)
	return true


func _restore_hp() -> void:
	var r: Object = game.run
	r.hp = r.max_hp
	r.invuln = maxf(float(r.invuln), 2.5)
	game._last_hp_warned = false


# ============================================================================================ finish

func _finish() -> void:
	if finished:
		return
	finished = true
	var g := game
	var r: Object = g.run
	g.state = "dying"
	g._death_t = 1.0 - FINISH_RESULTS_DELAY
	g.input.enabled = false
	g.input.reset()
	g.hud.clear_banners()
	g.hud.event_end()
	g.tutorial.hide_drag_hint()
	if str(g.event_state) == "active" and bool(g._cap.get("world_end_event", false)):
		g.world.call("end_event")
	g.event_state = "idle"
	g.event_id = ""
	r.score_boost = 1.0
	if r.fever_active():
		g._end_fever()
	g._stop_charge_sfx()
	if g.has_method("_pw_end"):
		g._pw_end()
	r.invuln = 99.0
	var c: Vector2 = g.player.a.center
	if g.fx.has_method("finish_line_burst") and not is_boss_level():
		g.fx.call("finish_line_burst", c.y)
	else:
		g.fx.celebrate(Vector2(g.view.x * 0.5, g.view.y * 0.45), 3)
	if g.overlay.has_method("level_complete"):
		g.overlay.call("level_complete")
	_sfx("finish", "milestone")
	Audio.haptic("success")
	g.camera.add_trauma(0.3)
	g.slowmo(0.5, 0.7)
	g._react("celebrate")
	var d: Dictionary = r.to_run_dict()
	decorate_run(d, true)
	var best_before := Save.best_score
	var lvl_before: Dictionary = {}
	if Progress.has_method("get_level_info"):
		lvl_before = Progress.call("get_level_info")
	g.end_result = Progress.end_run(d)
	g.end_result["_run"] = d
	g.end_result["_best_before"] = best_before
	if not lvl_before.is_empty():
		g.end_result["_level_before"] = lvl_before
	if Progress.has_method("get_level_info"):
		g.end_result["_level_after"] = Progress.call("get_level_info")


## Adds the adventure outcome to the run dict (before Progress.end_run): d.level_id, d.adventure = {
##   level_id, name, world, index, boss, finished, mask (this run), stars, best_stars, new_stars, first_clear,
##   new_best, reward (granted), granted, next_id, next_unlocked, unlocked_world, world_complete,
##   objectives: [{type, text, target, value, done}]}. Stars / rewards are stored + granted here.
func decorate_run(d: Dictionary, fin: bool) -> void:
	d["mode"] = "adventure"
	d["level_id"] = level_id
	if not outcome.is_empty():
		d["adventure"] = outcome
		return
	var stats := live_stats(fin)
	var mask := AD.evaluate(level_id, stats)
	var rec := {}
	var granted := {}
	if fin:
		rec = AD.record_result(level_id, mask, int(d.get("score", 0)))
		granted = AD.grant(rec.get("reward", {}))
		Progress.track("level_clear")
		if int(rec.get("new_stars", 0)) > 0:
			Progress.track("stars", int(rec.new_stars))
		if is_boss_level():
			Progress.track("boss")
	var objs: Array = []
	for i in (lv.objectives as Array).size():
		var o: Dictionary = lv.objectives[i]
		objs.append({"type": o.type, "text": o.text, "target": o.target, "value": AD.objective_value(o, stats),
			"done": (mask & (1 << i)) != 0, "had": (AD.mask_of(level_id) & (1 << i)) != 0})
	var nxt := AD.next_level_id(level_id)
	outcome = {
		"level_id": level_id, "name": str(lv.name), "world": int(lv.world), "index": int(lv.index),
		"boss": is_boss_level(), "finished": fin, "mask": mask, "stars": AD.popcount(mask),
		"best_stars": int(rec.get("best_stars", AD.stars_of(level_id))), "new_stars": int(rec.get("new_stars", 0)),
		"first_clear": bool(rec.get("first_clear", false)), "new_best": bool(rec.get("new_best", false)),
		"reward": rec.get("reward", {}), "granted": granted, "next_id": nxt,
		"next_unlocked": nxt != "" and AD.is_level_unlocked(nxt), "unlocked_world": int(rec.get("unlocked_world", 0)),
		"world_complete": bool(rec.get("world_complete", false)), "objectives": objs,
		"world_name": str(lv.world_name), "color": lv.color,
	}
	d["adventure"] = outcome


# ============================================================================================ boss

func _hook_boss(b: Node2D) -> void:
	_boss = b
	b.connect("damaged", _on_boss_damaged)
	b.connect("phase_changed", _on_boss_phase)
	b.connect("attack_started", _on_boss_attack)
	b.connect("core_spawned", _on_core_spawned)
	b.connect("defeated", _on_boss_defeated)
	if ResourceLoader.exists("res://assets/audio/music/boss.ogg"):
		Audio.play_music("boss")
	if game.overlay.has_method("boss_warning"):
		game.overlay.call("boss_warning")
	game.hud.banner(str(lv.get("boss_name", "BOSS")).to_upper(), "Grab the cores, dash into the glowing core!",
		_boss_color(), "warn")
	Audio.haptic("heavy")
	game.camera.add_trauma(0.35)


func _boss_color() -> Color:
	var c: Variant = lv.get("color", Art.C_CORAL)
	return c if c is Color else Color(str(c))


func _on_boss_damaged(amount: int, pos: Vector2, hp_left: int) -> void:
	var col := _boss_color()
	if game.fx.has_method("boss_hit"):
		game.fx.call("boss_hit", pos, col)
	else:
		game.fx.burst(pos, col, 16, 380.0, 9.0, "star", 300.0, 0.6)
	_sfx("boss_hit", "smash")
	Audio.haptic("medium")
	game.camera.add_trauma(0.32 + 0.1 * float(amount))
	var pts: int = game.run._bonus(BOSS_HIT_POINTS * float(amount))
	game.hud.popup(pos + Vector2(0, -40), "CRITICAL!" if amount >= 2 else "HIT!", "+%d" % pts, Art.C_GOLD)
	if hp_left > 0 and hud_node != null:
		hud_node.call("flash_boss")


func _on_boss_phase(phase: int) -> void:
	game.hud.banner("PHASE %d" % phase, "It's getting angry!", _boss_color(), "warn")
	_sfx("boss_roar", "warning")
	game.camera.add_trauma(0.5)
	game.overlay.flash(Color(1, 1, 1, 0.4), 0.3)


func _on_boss_attack(id: String) -> void:
	if id == "roar":
		_sfx("boss_roar", "warning")
		game.camera.add_trauma(0.25)
	else:
		_sfx("boss_attack", "warning", -6.0)


func _on_core_spawned(_pos: Vector2) -> void:
	if not _cores_hinted:
		_cores_hinted = true
		game.hud.hint("Grab the power cores!", "bolt", Art.C_GOLD)


func _on_boss_defeated(pos: Vector2) -> void:
	boss_defeated = true
	_finish_delay = 1.4
	game.run.invuln = 99.0
	var col := _boss_color()
	if game.fx.has_method("boss_explode"):
		game.fx.call("boss_explode", pos, col)
	else:
		game.fx.celebrate(pos, 3)
	_sfx("boss_defeat", "milestone")
	Audio.haptic("success")
	game.camera.add_trauma(0.95)
	game.overlay.flash(Color(1, 1, 1, 0.7), 0.4)
	game.slowmo(0.35, 0.9)
	game.hud.banner("BOSS DEFEATED!", str(lv.get("boss_name", "")), Art.C_GOLD, "best")


# ============================================================================================ navigation

func _on_next() -> void:
	var nxt := AD.next_level_id(level_id)
	if nxt == "" or not AD.is_level_unlocked(nxt):
		_on_map()
		return
	game._leave()
	Router.goto("game", {"mode": "adventure", "level_id": nxt})


func _on_map() -> void:
	game._leave()
	Router.goto("world_map", {"focus": AD.next_level_id(level_id) if bool(outcome.get("finished", false)) else level_id})


func _sfx(id: String, fallback: String, vol: float = 0.0) -> void:
	if Audio.has_sfx(id):
		Audio.play_sfx(id, 1.0, vol)
	elif fallback != "" and Audio.has_sfx(fallback):
		Audio.play_sfx(fallback, 1.0, vol)
