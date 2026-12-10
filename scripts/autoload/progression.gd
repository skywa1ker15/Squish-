extends Node
## Autoload "Progress" — stats, missions, achievements, daily challenge & daily login rewards, player level / XP,
## the high-score goal ladder and the Goo Capsule machine.
## v1.2: rewards (grant_reward), Goo Pass seasons, chests (free every 4 h, star milestones, shop), power-up
## upgrades, weekly challenges, profile titles, comeback gift, streak shields (1 free missed day per week).
## v1.2 state lives in Save.section(): "pass", "chests", "weekly", "powerups", "shop", "profile".
## All persistent state lives in Save.data ("stats", "missions", "achievements", "daily", "login", "player",
## "capsule", "goals"). Everything is earned by playing: there are no real-money purchases anywhere.

signal mission_completed(mission: Dictionary)
signal achievement_unlocked(achievement: Dictionary)
signal item_unlocked(kind: String, id: String)
## Emitted for every level gained (info = {"level","reward_text","coins","tokens","items","title"}).
signal level_up(info: Dictionary)
## v1.2: something claimable / meta state changed (pass XP, chests, weekly, titles...) -> menus refresh dots.
signal meta_changed
signal pass_tier_reached(tier: int)

const MAX_EVENTS := ["combo", "time", "score", "no_hit_time", "coins_run", "clean_score"]
## track() event -> run dict key used to reconcile at end_run
const RUN_KEYS := {"droplet": "droplets", "rare": "rares", "multi": "multis", "split": "splits", "hit": "hits",
	"near_miss": "near_misses", "dash": "dashes", "smash": "smashes", "perfect": "perfects", "fever": "fevers",
	"event": "events"}
const ACTIVE_MISSIONS := 3
const MAX_PLAYER_LEVEL := 99

## Testing hook: {"year","month","day"} overrides the system date when non-empty.
var date_override: Dictionary = {}

var _in_run := false
var _run_mode := "endless"
var _run: Dictionary = {}        # event -> count (this run)
var _run_max: Dictionary = {}    # event -> best value (this run)
var _run_start: Dictionary = {}  # mission serial -> progress at run start
var _run_missions: Array = []    # missions completed during the current run
var _run_achievements: Array = []
var _run_unlocks: Array = []
var _last_combo := 0
var _rng := RandomNumberGenerator.new()
## Testing hook: unix seconds override for the free-chest timer (-1 = system clock).
var time_override := -1
var _pass_queue := 0           # pass XP waiting to be applied (mission completions inside other updates)
var _flushing := false
var _run_pass_xp := 0          # pass XP gained during the current run (for the results)
var _run_pass_tiers: Array = []


func _ready() -> void:
	_rng.randomize()
	_ensure_missions()
	_ensure_meta()
	check_comeback()
	if not Save.data_reset.is_connected(_on_data_reset):
		Save.data_reset.connect(_on_data_reset)
	# retroactive check (e.g. after an update added achievements); deferred so Notify is ready
	refresh_unlocks.call_deferred()


func _on_data_reset() -> void:
	_in_run = false
	_ensure_missions()
	_ensure_meta()
	check_comeback()


## Initialises v1.1 sections for saves made before they existed (no retroactive goal payouts).
func _ensure_meta() -> void:
	if Save.data.is_empty():
		return
	var g: Dictionary = Save.data["goals"]
	if int(g.get("claimed", -1)) < 0:
		var claimed := 0
		for rung in GameData.GOAL_LADDER:
			if int(rung) <= Save.best_score:
				claimed = int(rung)
		while GameData.goal_above(claimed) <= Save.best_score:
			claimed = GameData.goal_above(claimed)
		g["claimed"] = claimed
		Save.mark_dirty()


# ================================================================================================ runs

## Start of a run. mode: "endless" | "daily".
func begin_run(mode: String) -> void:
	_in_run = true
	_run_mode = mode
	_run = {}
	_run_max = {}
	_run_missions = []
	_run_achievements = []
	_run_unlocks = []
	_last_combo = 0
	_run_start = {}
	_run_pass_xp = 0
	_run_pass_tiers = []
	_run_max["zone_reached"] = 1
	_ensure_missions()
	for m in _missions():
		_run_start[int(m["serial"])] = int(m["progress"])


## Live run events (real-time mission progress + notifications). Events:
## "droplet", "rare", "multi", "heart", "split", "merge", "squeeze_pass", "bounce_pad", "safe_zone", "hit",
## "combo" (amount = current combo), "time" (amount = seconds survived, int), "score" (amount = current score),
## "no_hit_time" (amount = seconds since last hit, int), "milestone" (amount = score milestone reached),
## v1.1: "near_miss", "dash", "smash", "perfect", "fever" (fever started), "event" (run event survived/started),
## "zone" (entered a new zone; amount = the zone number reached, e.g. 2, or 1 to just count it).
## v1.2: "powerup" (power-up picked up / activated) is a run event; "level_clear", "stars" (amount = stars
## earned), "boss" (boss defeated) are applied immediately (they also work outside a run, e.g. from results).
func track(event: String, amount: int = 1) -> void:
	if event == "level_clear" or event == "stars" or event == "boss":
		_meta_event(event, maxi(amount, 0))
		return
	if not _in_run:
		begin_run("endless")
	match event:
		"combo":
			if amount >= 10 and _last_combo < 10:
				_run["combo10"] = int(_run.get("combo10", 0)) + 1
			_last_combo = amount
			_run_max["combo"] = maxi(int(_run_max.get("combo", 0)), amount)
		"time", "no_hit_time":
			_run_max[event] = maxi(int(_run_max.get(event, 0)), amount)
		"score":
			_run_max["score"] = maxi(int(_run_max.get("score", 0)), amount)
			if int(_run.get("hit", 0)) == 0:
				_run_max["clean_score"] = maxi(int(_run_max.get("clean_score", 0)), amount)
		"milestone":
			_run["milestone"] = int(_run.get("milestone", 0)) + 1
		"zone":
			_run["zone"] = int(_run.get("zone", 0)) + 1
			_run_max["zone_reached"] = maxi(maxi(int(_run_max.get("zone_reached", 1)), int(_run["zone"]) + 1), amount)
		"hit":
			_run["hit"] = int(_run.get("hit", 0)) + maxi(amount, 1)
			_last_combo = 0
		_:
			_run[event] = int(_run.get(event, 0)) + amount
	_update_missions(true)
	_check_achievements(true)
	_check_special_unlocks(true)
	_flush_pass_xp()


## End of run. run keys: mode, score, time (s), droplets, rares, multis, best_combo, splits, hits, distance (px),
## coins (earned in run), theme, death_cause (String), daily_objective_met (bool)
## v1.1 optional keys: near_misses, dashes, smashes, perfects, fevers, events (counts), zones (highest zone
## number reached, 1 = never left the first zone).
## Returns: {"coins_total": int, "new_best": bool, "best": int, "missions": Array[Dictionary],
##           "achievements": Array[Dictionary], "unlocks": Array[{"kind","id"}], "daily_reward": int,
##           "xp_gained": int, "xp_breakdown": Array[[label, xp]], "level": int (after the run),
##           "level_before": int, "xp_before": int, "xp_next_before": int, "xp": int, "xp_next": int,
##           "level_ups": Array[{"level","reward_text","coins","tokens","items","title"}],
##           "next_goal": {"score","text","reward"}, "goals_beaten": Array[{"score","reward"}], "goal_reward": int,
##           v1.2: "mode", "pass_xp": int (gained this run), "pass_tiers": Array[int] (tiers reached), "pass": pass_info()}
## v1.2: mode "adventure" counts XP, missions, pass and weekly progress but never touches the endless best score
## or the goal ladder. Optional run key "powerups" (count) reconciles with track("powerup").
func end_run(run: Dictionary) -> Dictionary:
	if not _in_run:
		begin_run(str(run.get("mode", "endless")))
	var mode := str(run.get("mode", _run_mode))
	var score := int(run.get("score", 0))
	var t := float(run.get("time", 0.0))
	var run_coins := int(run.get("coins", 0))

	# --- reconcile live tracking with the authoritative run summary
	var adventure := mode == "adventure"
	for ev in RUN_KEYS:
		var v := int(run.get(RUN_KEYS[ev], 0))
		if v > int(_run.get(ev, 0)):
			_run[ev] = v
	if int(run.get("powerups", 0)) > int(_run.get("powerup", 0)):
		_run["powerup"] = int(run["powerups"])
	_run_max["score"] = maxi(int(_run_max.get("score", 0)), score)
	_run_max["time"] = maxi(int(_run_max.get("time", 0)), int(t))
	_run_max["combo"] = maxi(int(_run_max.get("combo", 0)), int(run.get("best_combo", 0)))
	_run_max["coins_run"] = run_coins
	var zones := maxi(int(run.get("zones", 1)), 1)
	_run["zone"] = maxi(int(_run.get("zone", 0)), zones - 1)
	_run_max["zone_reached"] = maxi(int(_run_max.get("zone_reached", 1)), zones)
	if int(run.get("hits", 0)) == 0 and int(_run.get("hit", 0)) == 0:
		_run_max["clean_score"] = maxi(int(_run_max.get("clean_score", 0)), score)
		_run_max["no_hit_time"] = maxi(int(_run_max.get("no_hit_time", 0)), int(t))
	_run["games"] = 1
	_run["score_sum"] = score
	_run["time_sum"] = int(t)

	# --- stats
	var s: Dictionary = Save.data["stats"]
	s["games_played"] = int(s["games_played"]) + 1
	s["total_score"] = int(s["total_score"]) + score
	s["best_combo"] = maxi(int(s["best_combo"]), int(_run_max.get("combo", 0)))
	s["total_droplets"] = int(s["total_droplets"]) + int(_run.get("droplet", 0))
	s["total_rares"] = int(s["total_rares"]) + int(_run.get("rare", 0))
	s["total_multis"] = int(s["total_multis"]) + int(_run.get("multi", 0))
	s["total_hearts"] = int(s["total_hearts"]) + int(_run.get("heart", 0))
	s["total_splits"] = int(s["total_splits"]) + int(_run.get("split", 0))
	s["total_merges"] = int(s["total_merges"]) + int(_run.get("merge", 0))
	s["total_squeezes"] = int(s["total_squeezes"]) + int(_run.get("squeeze_pass", 0))
	s["total_bounces"] = int(s["total_bounces"]) + int(_run.get("bounce_pad", 0))
	s["total_safe_zones"] = int(s["total_safe_zones"]) + int(_run.get("safe_zone", 0))
	s["total_hits"] = int(s["total_hits"]) + int(_run.get("hit", 0))
	s["total_time"] = float(s["total_time"]) + t
	s["longest_run"] = maxf(float(s["longest_run"]), t)
	s["total_distance"] = float(s["total_distance"]) + float(run.get("distance", 0.0))
	s["best_no_hit"] = maxi(int(s["best_no_hit"]), int(_run_max.get("no_hit_time", 0)))
	s["total_near_misses"] = int(s.get("total_near_misses", 0)) + int(_run.get("near_miss", 0))
	s["total_dashes"] = int(s.get("total_dashes", 0)) + int(_run.get("dash", 0))
	s["total_smashes"] = int(s.get("total_smashes", 0)) + int(_run.get("smash", 0))
	s["total_perfects"] = int(s.get("total_perfects", 0)) + int(_run.get("perfect", 0))
	s["total_fevers"] = int(s.get("total_fevers", 0)) + int(_run.get("fever", 0))
	s["total_events"] = int(s.get("total_events", 0)) + int(_run.get("event", 0))
	s["total_zones"] = int(s.get("total_zones", 0)) + int(_run.get("zone", 0))
	s["best_zone"] = maxi(int(s.get("best_zone", 1)), int(_run_max.get("zone_reached", 1)))
	s["total_powerups"] = int(s.get("total_powerups", 0)) + int(_run.get("powerup", 0))
	if adventure:
		s["games_adventure"] = int(s.get("games_adventure", 0)) + 1
	var cause := str(run.get("death_cause", ""))
	if cause != "":
		var dbc: Dictionary = s["deaths_by_cause"]
		dbc[cause] = int(dbc.get(cause, 0)) + 1
	var prev_best := Save.best_score
	var new_best := score > prev_best and not adventure
	if new_best:
		Save.set_best_score(score)
	s["best_score"] = Save.best_score

	# --- coins earned in the run
	if run_coins > 0:
		Save.add_coins(run_coins)

	# --- daily challenge
	var daily_reward := 0
	if mode == "daily":
		var dc := get_daily_challenge()
		var met := bool(run.get("daily_objective_met", false)) or daily_objective_met(run)
		var dd: Dictionary = Save.data["daily"]
		var key: String = dc["date_key"]
		if dd.get("best_key", "") != key:
			dd["best_key"] = key
			dd["best_today"] = 0
		dd["best_today"] = maxi(int(dd["best_today"]), score)
		s["best_daily_score"] = maxi(int(s["best_daily_score"]), score)
		if met and not bool(dc["completed"]):
			var today := _day_number(_today())
			var last := int(dd.get("last_completed_day", -100))
			var keep := last == today - 1
			if not keep and last == today - 2 and int(dd.get("streak", 0)) > 0 and _shield_free("daily", last + 1):
				keep = true
				_use_shield("daily", last + 1)
			dd["streak"] = int(dd.get("streak", 0)) + 1 if keep else 1
			dd["last_completed_day"] = today
			dd["completed_key"] = key
			s["daily_completed"] = int(s["daily_completed"]) + 1
			s["daily_streak"] = int(dd["streak"])
			daily_reward = int(dc["reward"])
			Save.add_coins(daily_reward)
			_run["daily"] = 1

	# --- missions (final pass), achievements & unlock rules
	_update_missions(false)
	_check_achievements(false)
	_check_special_unlocks(false)

	# --- goal ladder (short-term score targets with a coin reward; endless / daily only)
	var goals_beaten: Array = [] if adventure else _claim_goals(score)
	var goal_reward := 0
	for g in goals_beaten:
		goal_reward += int(g["reward"])

	# --- XP & levels
	var before := get_level_info()
	var met_daily := mode == "daily" and daily_reward > 0
	var eff := run.duplicate()
	for ev in RUN_KEYS:
		eff[RUN_KEYS[ev]] = int(_run.get(ev, 0))
	eff["zones"] = int(_run_max.get("zone_reached", 1))
	var breakdown := run_xp_breakdown(eff, _run_missions.size(), _run_achievements.size(), new_best, met_daily)
	var xp := 0
	for e in breakdown:
		xp += int(e[1])
	if int(s["games_played"]) == 1 and int(before["level"]) == 1:
		# the very first run always reaches level 2
		var need := int(before["xp_next"]) - int(before["xp"])
		if xp < need:
			breakdown.append(["First run", need - xp])
			xp = need
	var level_ups := add_xp(xp)
	# level-based achievements & items
	_check_achievements(false)

	# --- v1.2: weekly challenges, Goo Pass
	for ev in ["droplet", "near_miss", "fever", "powerup", "smash"]:
		_weekly_add(ev, int(_run.get(ev, 0)))
	_weekly_add("games", 1)
	_weekly_add("score_sum", score)
	if daily_reward > 0:
		_weekly_add("daily", 1)
	var pxp: int = int(GameData.PASS_XP["run"]) + mini(score / int(GameData.PASS_XP["run_score_div"]), int(GameData.PASS_XP["run_score_cap"]))
	if daily_reward > 0:
		pxp += int(GameData.PASS_XP["daily"])
	_pass_queue += pxp
	_flush_pass_xp()

	var completed: Array = _run_missions.duplicate()
	_refill_missions()
	_in_run = false
	if not Save.data.is_empty():
		_profile()["last_seen_day"] = _today_number()
	Save.mark_dirty(true)
	meta_changed.emit()
	var after := get_level_info()
	return {"coins_total": Save.coins, "new_best": new_best, "best": Save.best_score,
		"missions": completed, "achievements": _run_achievements.duplicate(), "unlocks": _run_unlocks.duplicate(),
		"daily_reward": daily_reward, "xp_gained": xp, "xp_breakdown": breakdown, "level": int(after["level"]),
		"xp": int(after["xp"]), "xp_next": int(after["xp_next"]), "level_before": int(before["level"]),
		"xp_before": int(before["xp"]), "xp_next_before": int(before["xp_next"]), "level_ups": level_ups,
		"next_goal": get_next_goal(), "goals_beaten": goals_beaten, "goal_reward": goal_reward,
		"mode": mode, "pass_xp": _run_pass_xp, "pass_tiers": _run_pass_tiers.duplicate(), "pass": pass_info()}


## XP for a finished run as [[label, xp], ...] (only non-zero entries). Pure: does not change any state.
func run_xp_breakdown(run: Dictionary, missions_done: int = 0, achievements_done: int = 0, new_best: bool = false,
		daily_met: bool = false) -> Array:
	var out: Array = []
	var score := int(run.get("score", 0))
	var t := float(run.get("time", 0.0))
	var add := func(label: String, v: int) -> void:
		if v > 0:
			out.append([label, v])
	add.call("Run", 20 + int(t * 0.4))
	add.call("Score", score / 20)
	add.call("Droplets", int(run.get("droplets", 0)) + int(run.get("rares", 0)) * 4)
	var skill := int(run.get("near_misses", 0)) * 3 + int(run.get("perfects", 0)) * 6 + int(run.get("smashes", 0)) * 4 \
		+ int(run.get("dashes", 0)) + int(run.get("fevers", 0)) * 15
	add.call("Skill", skill)
	var zones := maxi(int(run.get("zones", 1)), 1)
	add.call("Zones & events", (zones - 1) * 30 + int(run.get("events", 0)) * 20)
	add.call("Missions", missions_done * 15 + achievements_done * 10)
	add.call("New best", 25 if new_best else 0)
	add.call("Daily", 50 if daily_met else 0)
	return out


## Re-evaluates achievements and score/streak unlocks against the stored stats (outside of runs).
func refresh_unlocks() -> void:
	if _in_run or Save.data.is_empty():
		return
	_run_achievements = []
	_run_unlocks = []
	_check_achievements(false)
	_check_special_unlocks(false)


func is_in_run() -> bool:
	return _in_run


# ================================================================================================ missions

func _missions() -> Array:
	var md: Dictionary = Save.data["missions"]
	if not (md.get("active") is Array):
		md["active"] = []
	return md["active"]


func _ensure_missions() -> void:
	if Save.data.is_empty():
		return
	var act := _missions()
	# drop entries whose template no longer exists
	for i in range(act.size() - 1, -1, -1):
		var m = act[i]
		if not (m is Dictionary) or GameData.mission_template(str(m.get("tid", ""))).is_empty():
			act.remove_at(i)
	var changed := false
	while act.size() < ACTIVE_MISSIONS:
		act.append(_new_mission(act))
		changed = true
	if changed:
		Save.mark_dirty()


func _new_mission(existing: Array) -> Dictionary:
	var used_t := {}
	var used_e := {}
	for m in existing:
		used_t[m["tid"]] = true
		var tmpl := GameData.mission_template(m["tid"])
		used_e[tmpl.get("event", "")] = true
	var pool: Array = []
	var weights: Array = []
	var recent: Array = Save.data["missions"].get("recent", [])
	for t in GameData.MISSIONS:
		if used_t.has(t["id"]) or used_e.has(t["event"]) or not _template_available(t):
			continue
		var w := 1.0
		if recent.has(t["id"]):
			w = 0.25
		pool.append(t)
		weights.append(w)
	if pool.is_empty():
		for t in GameData.MISSIONS:
			if not used_t.has(t["id"]):
				pool.append(t)
				weights.append(1.0)
	var total := 0.0
	for w in weights:
		total += w
	var r := _rng.randf() * total
	var pick: Dictionary = pool[0]
	for i in pool.size():
		r -= weights[i]
		if r <= 0.0:
			pick = pool[i]
			break
	var done_count := int(Save.data["stats"].get("missions_completed", 0))
	var base_tier := mini(done_count / 5, 3)
	var tier := clampi(base_tier - (1 if _rng.randf() < 0.3 else 0), 0, 3)
	var target := mission_target(pick, tier)
	var reward := int(round(float(pick["reward"]) * (1.0 + 0.6 * tier) / 5.0) * 5)
	var md: Dictionary = Save.data["missions"]
	md["serial"] = int(md.get("serial", 0)) + 1
	return {"tid": pick["id"], "target": target, "reward": reward, "progress": 0, "done": false,
		"tier": tier, "serial": md["serial"]}


## Is a mission template offered to this player yet? (new mechanics only after they were seen)
func _template_available(t: Dictionary) -> bool:
	var st: Dictionary = Save.data["stats"]
	if int(st.get("games_played", 0)) < int(t.get("min_games", 0)):
		return false
	if t.has("unlock_stat") and float(st.get(str(t["unlock_stat"]), 0)) <= 0.0:
		return false
	if bool(t.get("needs_adventure", false)) and not adventure_available():
		return false
	return true


## Target for a template at a tier. "dynamic": "best" templates scale with the player's best score.
func mission_target(t: Dictionary, tier: int) -> int:
	var targets: Array = t["targets"]
	var v := float(targets[clampi(tier, 0, targets.size() - 1)])
	if str(t.get("dynamic", "")) == "best":
		return GameData.nice_round(maxf(float(Save.best_score), 1500.0) * v)
	return int(v)


func _value_for(m: Dictionary, live: bool) -> int:
	var tmpl := GameData.mission_template(m["tid"])
	var ev: String = tmpl.get("event", "")
	var start := int(_run_start.get(int(m["serial"]), m["progress"])) if live or _in_run else int(m["progress"])
	match tmpl.get("kind", "run"):
		"total":
			return start + int(_run.get(ev, 0))
		"max":
			return maxi(start, int(_run_max.get(ev, 0)))
		_:
			return maxi(start, int(_run.get(ev, 0)))


func _update_missions(live: bool) -> void:
	for m in _missions():
		if bool(m["done"]):
			continue
		if not _run_start.has(int(m["serial"])):
			_run_start[int(m["serial"])] = int(m["progress"])
		var v := mini(_value_for(m, live), int(m["target"]))
		if v != int(m["progress"]):
			m["progress"] = v
			Save.mark_dirty()
		if v >= int(m["target"]):
			_complete_mission(m, live)


func _complete_mission(m: Dictionary, live: bool) -> void:
	m["done"] = true
	m["progress"] = int(m["target"])
	var info := _mission_public(m)
	Save.add_coins(int(m["reward"]))
	var s: Dictionary = Save.data["stats"]
	s["missions_completed"] = int(s["missions_completed"]) + 1
	_run_missions.append(info)
	_weekly_add("mission", 1)
	_pass_queue += int(GameData.PASS_XP["mission"])
	Save.mark_dirty()
	if live:
		Notify.mission_complete(info["desc"], int(m["reward"]))
	mission_completed.emit(info)


func _refill_missions() -> void:
	var act := _missions()
	var md: Dictionary = Save.data["missions"]
	var recent: Array = md.get("recent", [])
	for i in act.size():
		if bool(act[i]["done"]):
			recent.append(act[i]["tid"])
			var others: Array = []
			for j in act.size():
				if j != i:
					others.append(act[j])
			act[i] = _new_mission(others)
	while recent.size() > 6:
		recent.remove_at(0)
	md["recent"] = recent
	_ensure_missions()
	_run_start = {}
	Save.mark_dirty()


func _mission_public(m: Dictionary) -> Dictionary:
	var tmpl := GameData.mission_template(m["tid"])
	var target := int(m["target"])
	var desc := str(tmpl.get("desc", "%s")) % GameData.format_int(target)
	return {"id": m["tid"], "desc": desc, "progress": int(m["progress"]), "target": target,
		"reward": int(m["reward"]), "done": bool(m["done"]), "icon": tmpl.get("icon", "target"),
		"kind": tmpl.get("kind", "run")}


## Missions can be rerolled once per day for free (not during a run, not completed ones).
func can_reroll_mission() -> bool:
	if _in_run or Save.data.is_empty():
		return false
	return _day_number(_today()) > int(Save.data["missions"].get("reroll_day", -100))


## Replaces active mission `index` with a different one. Returns its public dict, or {} if not allowed.
func reroll_mission(index: int) -> Dictionary:
	if not can_reroll_mission():
		return {}
	var act := _missions()
	if index < 0 or index >= act.size() or bool(act[index]["done"]):
		return {}
	var m := _new_mission(act)
	# keep the same difficulty tier feel: never reroll into an already-progressed state
	act[index] = m
	Save.data["missions"]["reroll_day"] = _day_number(_today())
	Save.mark_dirty(true)
	return _mission_public(m)


## [{"id","desc","progress","target","reward","done","icon","kind"}] — always 3 active missions
func get_active_missions() -> Array:
	_ensure_missions()
	var out: Array = []
	for m in _missions():
		out.append(_mission_public(m))
	return out


# ================================================================================================ achievements

## Lifetime stat value, including the current run while one is in progress (live).
func _stat_value(stat: String, live: bool) -> float:
	var s: Dictionary = Save.data["stats"]
	var base := float(s.get(stat, 0))
	if stat == "items_owned":
		return float(Save.owned_count())
	if stat == "player_level":
		return float(Save.data["player"].get("level", 1))
	if stat == "hats_owned":
		return float((Save.data.get("owned", {}).get("hat", []) as Array).size() - 1)
	if stat == "total_stars":
		var adv := adventure_total_stars()
		return maxf(float(adv), base)
	if not (live and _in_run):
		return base
	match stat:
		"best_score":
			if _run_mode == "adventure":
				return base
			return maxf(base, float(_run_max.get("score", 0)))
		"total_powerups":
			return base + float(_run.get("powerup", 0))
		"best_combo":
			return maxf(base, float(_run_max.get("combo", 0)))
		"longest_run":
			return maxf(base, float(_run_max.get("time", 0)))
		"best_no_hit":
			return maxf(base, float(_run_max.get("no_hit_time", 0)))
		"total_droplets":
			return base + float(_run.get("droplet", 0))
		"total_rares":
			return base + float(_run.get("rare", 0))
		"total_splits":
			return base + float(_run.get("split", 0))
		"total_squeezes":
			return base + float(_run.get("squeeze_pass", 0))
		"total_bounces":
			return base + float(_run.get("bounce_pad", 0))
		"total_near_misses":
			return base + float(_run.get("near_miss", 0))
		"total_smashes":
			return base + float(_run.get("smash", 0))
		"total_perfects":
			return base + float(_run.get("perfect", 0))
		"total_fevers":
			return base + float(_run.get("fever", 0))
		"total_events":
			return base + float(_run.get("event", 0))
		"total_zones":
			return base + float(_run.get("zone", 0))
		"best_zone":
			return maxf(base, float(_run_max.get("zone_reached", 1)))
	return base


func _check_achievements(live: bool) -> void:
	var got: Dictionary = Save.data["achievements"]
	for a in GameData.ACHIEVEMENTS:
		if got.has(a["id"]):
			continue
		if _stat_value(a["stat"], live) >= float(a["target"]):
			_unlock_achievement(a)


func _unlock_achievement(a: Dictionary) -> void:
	Save.data["achievements"][a["id"]] = int(Time.get_unix_time_from_system())
	var s: Dictionary = Save.data["stats"]
	s["achievements_unlocked"] = int(s["achievements_unlocked"]) + 1
	Save.add_coins(int(a["reward"]))
	var info := _achievement_public(a)
	_run_achievements.append(info)
	Save.mark_dirty()
	Notify.achievement(a["name"], "%s  ·  +%d Goo" % [a["desc"], int(a["reward"])])
	achievement_unlocked.emit(info)
	for it in GameData.items_with_unlock("achievement:" + str(a["id"])):
		_grant_item(it["kind"], it["id"])
	# collector etc. may chain
	if a["stat"] != "items_owned":
		_check_collector()


func _check_collector() -> void:
	var got: Dictionary = Save.data["achievements"]
	for a in GameData.ACHIEVEMENTS:
		if a["stat"] == "items_owned" and not got.has(a["id"]) and Save.owned_count() >= int(a["target"]):
			_unlock_achievement(a)


## Unlocks driven by best score / daily streak.
func _check_special_unlocks(live: bool) -> void:
	var best := _stat_value("best_score", live)
	var streak := float(Save.data["daily"].get("streak", 0))
	for k in GameData.KINDS:
		for it in GameData.items(k):
			var u: String = it["unlock"]
			if Save.is_owned(k, it["id"]):
				continue
			if u.begins_with("best_score:") and best >= float(u.substr(11)):
				_grant_item(k, it["id"])
			elif u.begins_with("daily_streak:") and streak >= float(u.substr(13)):
				_grant_item(k, it["id"])
			elif u.begins_with("level:") and int(Save.data["player"].get("level", 1)) >= int(u.substr(6)):
				_grant_item(k, it["id"])


func _grant_item(kind: String, id: String) -> void:
	if Save.is_owned(kind, id):
		return
	Save.own(kind, id)
	_run_unlocks.append({"kind": kind, "id": id})
	Notify.unlock(kind, id)
	item_unlocked.emit(kind, id)
	_check_collector()


## Call after a purchase so ownership-based achievements update.
func notify_item_acquired(_kind: String = "", _id: String = "") -> void:
	_check_collector()


func _achievement_public(a: Dictionary) -> Dictionary:
	var got: Dictionary = Save.data["achievements"]
	var unlocked := got.has(a["id"])
	var target := int(a["target"])
	var prog := int(minf(_stat_value(a["stat"], false), float(target)))
	if unlocked:
		prog = target
	var items := GameData.items_with_unlock("achievement:" + str(a["id"]))
	return {"id": a["id"], "name": a["name"], "desc": a["desc"], "unlocked": unlocked, "reward": int(a["reward"]),
		"progress": prog, "target": target, "item": items[0] if items.size() > 0 else {}}


## [{"id","name","desc","unlocked": bool,"reward": int, "progress": int, "target": int}]
func get_achievements() -> Array:
	var out: Array = []
	for a in GameData.ACHIEVEMENTS:
		out.append(_achievement_public(a))
	return out


# ================================================================================================ dates

func _today() -> Dictionary:
	if not date_override.is_empty():
		return date_override
	return Time.get_date_dict_from_system()


static func date_key_of(d: Dictionary) -> String:
	return "%04d-%02d-%02d" % [int(d["year"]), int(d["month"]), int(d["day"])]


static func _day_number(d: Dictionary) -> int:
	var unix := Time.get_unix_time_from_datetime_dict({"year": int(d["year"]), "month": int(d["month"]),
		"day": int(d["day"]), "hour": 12, "minute": 0, "second": 0})
	return int(floor(unix / 86400.0))


## Seconds until local midnight (for countdowns).
func seconds_to_midnight() -> int:
	var t := Time.get_time_dict_from_system()
	return maxi(86400 - (int(t["hour"]) * 3600 + int(t["minute"]) * 60 + int(t["second"])), 0)


# ================================================================================================ daily challenge

const _DAILY_OBJECTIVES := {
	"score": [2500, 6000, 250, "Score %s points"],
	"droplets": [60, 140, 10, "Collect %s droplets"],
	"time": [60, 150, 15, "Survive %s seconds"],
	"combo": [15, 35, 5, "Reach a %sx combo"],
	"splits": [3, 7, 1, "Split %s times"],
}


## Deterministic challenge for an explicit date dict {"year","month","day"}.
func daily_challenge_for(date: Dictionary) -> Dictionary:
	var key := date_key_of(date)
	var rng := RandomNumberGenerator.new()
	rng.seed = ("squish-daily-" + key).hash()
	var seed_v := rng.randi() & 0x7fffffff
	# rotate themes so consecutive days differ: base from the day number, jitter by rng
	var dn := _day_number(date)
	var themes: Array = GameData.THEME_IDS
	var theme: String = themes[posmod(dn * 3 + rng.randi_range(0, 1), themes.size())]
	var mods: Array = GameData.MODIFIER_IDS.slice(1)
	var modifier: String = mods[posmod(dn * 5 + rng.randi_range(0, 2), mods.size())]
	var objs: Array = _DAILY_OBJECTIVES.keys()
	var objective: String = objs[posmod(dn + rng.randi_range(0, 3), objs.size())]
	if objective == "splits" and modifier == "glass":
		objective = "droplets"
	var spec: Array = _DAILY_OBJECTIVES[objective]
	var lo: int = spec[0]
	var hi: int = spec[1]
	var step: int = spec[2]
	var target := lo + int(round(rng.randf() * float(hi - lo) / step)) * step
	if modifier == "glass" and objective == "time":
		target = maxi(lo, target - 30)
	var reward := 150 + rng.randi_range(0, 10) * 10
	var mi := GameData.modifier_info(modifier)
	var dd: Dictionary = Save.data.get("daily", {})
	return {"date_key": key, "seed": seed_v, "theme": theme, "modifier": modifier, "modifier_name": mi["name"],
		"modifier_desc": mi["desc"], "objective": objective, "target": target,
		"desc": str(spec[3]) % GameData.format_int(target), "reward": reward,
		"completed": dd.get("completed_key", "") == key,
		"best": int(dd.get("best_today", 0)) if dd.get("best_key", "") == key else 0}


## {"date_key": "2026-12-04", "seed": int, "theme": String, "modifier": String, "modifier_name": String,
##  "objective": "score"|"droplets"|"time"|"combo"|"splits", "target": int, "desc": String, "reward": int,
##  "completed": bool}
func get_daily_challenge() -> Dictionary:
	return daily_challenge_for(_today())


## Is the daily objective met by this (partial) run dict? (used live by the HUD)
func daily_objective_met(run: Dictionary) -> bool:
	var dc := get_daily_challenge()
	return daily_objective_value(run, dc["objective"]) >= int(dc["target"])


func daily_objective_value(run: Dictionary, objective: String) -> int:
	match objective:
		"score":
			return int(run.get("score", 0))
		"droplets":
			return int(run.get("droplets", 0))
		"time":
			return int(run.get("time", 0))
		"combo":
			return int(run.get("best_combo", run.get("combo", 0)))
		"splits":
			return int(run.get("splits", 0))
	return 0


func daily_streak() -> int:
	var dd: Dictionary = Save.data["daily"]
	var last := int(dd.get("last_completed_day", -100))
	var today := _day_number(_today())
	if last < today - 1:
		# v1.2 streak shield: one missed day per week is forgiven
		if last == today - 2 and _shield_free("daily", last + 1):
			return int(dd.get("streak", 0))
		return 0
	return int(dd.get("streak", 0))


# ================================================================================================ login rewards

func can_claim_daily_reward() -> bool:
	return _day_number(_today()) > int(Save.data["login"].get("last_day", -100))


## The calendar day (1..7) that is claimable today, or the day claimed today if already claimed.
func daily_reward_day() -> int:
	var lg: Dictionary = Save.data["login"]
	var today := _day_number(_today())
	var last := int(lg.get("last_day", -100))
	var day := int(lg.get("day", 0))
	if today == last:
		return clampi(day, 1, 7)
	if today == last + 1 and day >= 1:
		return (day % 7) + 1
	# v1.2 streak shield: one missed day per week keeps the calendar going
	if today == last + 2 and day >= 1 and _shield_free("login", last + 1):
		return (day % 7) + 1
	return 1


## Days already claimed in the current 7-day cycle (0..7), as shown on the calendar.
func daily_reward_claimed_count() -> int:
	var d := daily_reward_day()
	return d if not can_claim_daily_reward() else d - 1


func daily_reward_coins(day: int) -> int:
	return int(GameData.DAILY_LOGIN_COINS[clampi(day, 1, 7) - 1])


## Returns {"day": int (1..7), "coins": int, "item": {"kind","id"} or {}}
func claim_daily_reward() -> Dictionary:
	if not can_claim_daily_reward():
		return {}
	var day := daily_reward_day()
	var lg: Dictionary = Save.data["login"]
	var today := _day_number(_today())
	var last_day := int(lg.get("last_day", -100))
	var continuing := today == last_day + 1
	if not continuing and today == last_day + 2 and int(lg.get("day", 0)) >= 1 and _shield_free("login", last_day + 1):
		continuing = true
		_use_shield("login", last_day + 1)
	lg["day"] = day
	lg["last_day"] = today
	lg["claims"] = int(lg.get("claims", 0)) + 1
	var s: Dictionary = Save.data["stats"]
	s["login_streak"] = int(s.get("login_streak", 0)) + 1 if continuing else 1
	var coins := daily_reward_coins(day)
	Save.add_coins(coins)
	var item := {}
	if day == 7:
		item = _pick_reward_item()
		if not item.is_empty():
			Save.own(item["kind"], item["id"])
			item_unlocked.emit(item["kind"], item["id"])
			_check_collector()
	_pass_queue += int(GameData.PASS_XP["login"])
	_flush_pass_xp()
	Save.mark_dirty(true)
	meta_changed.emit()
	return {"day": day, "coins": coins, "item": item, "pass_xp": int(GameData.PASS_XP["login"])}


## Cheapest locked coin item (deterministic), preferring skins/eyes/trails.
func _pick_reward_item() -> Dictionary:
	var best := {}
	var best_price := 1 << 30
	for k in ["skin", "eyes", "trail", "effect", "theme", "hat"]:
		for it in GameData.items(k):
			if it["unlock"] != "coins" or Save.is_owned(k, it["id"]):
				continue
			var p := int(it["price"]) + (300 if k == "theme" else 0)
			if p < best_price:
				best_price = p
				best = {"kind": k, "id": it["id"]}
	return best


## Preview of what day 7 will give (for the calendar). {} if everything is owned.
func daily_reward_item_preview() -> Dictionary:
	return _pick_reward_item()


# ================================================================================================ stats

## Flat dictionary of lifetime statistics.
func get_stats() -> Dictionary:
	var s: Dictionary = (Save.data.get("stats", {}) as Dictionary).duplicate(true)
	s["best_score"] = Save.best_score
	s["items_owned"] = Save.owned_count()
	s["daily_streak"] = daily_streak()
	s["coins"] = Save.coins
	s["player_level"] = int(Save.data["player"].get("level", 1))
	s["hats_owned"] = int(_stat_value("hats_owned", false))
	s["total_stars"] = int(_stat_value("total_stars", false))
	return s


# ================================================================================================ player level

## {"level": int, "xp": int (progress inside the level), "xp_next": int (needed for the next level),
##  "total_xp": int, "title": String, "color": Color}
func get_level_info() -> Dictionary:
	var p: Dictionary = Save.data.get("player", {})
	var lvl := maxi(int(p.get("level", 1)), 1)
	return {"level": lvl, "xp": int(p.get("xp", 0)), "xp_next": GameData.xp_for_level(lvl),
		"total_xp": int(p.get("total_xp", 0)), "title": GameData.level_title(lvl), "color": GameData.level_color(lvl)}


## Adds XP, applies every level reward reached. Returns the level-ups [{"level","reward_text",...}].
func add_xp(amount: int) -> Array:
	var ups: Array = []
	if amount <= 0:
		return ups
	var p: Dictionary = Save.data["player"]
	p["xp"] = int(p.get("xp", 0)) + amount
	p["total_xp"] = int(p.get("total_xp", 0)) + amount
	Save.data["stats"]["total_xp"] = int(p["total_xp"])
	while int(p["level"]) < MAX_PLAYER_LEVEL and int(p["xp"]) >= GameData.xp_for_level(int(p["level"])):
		p["xp"] = int(p["xp"]) - GameData.xp_for_level(int(p["level"]))
		p["level"] = int(p["level"]) + 1
		ups.append(_apply_level_reward(int(p["level"])))
	if int(p["level"]) >= MAX_PLAYER_LEVEL:
		p["xp"] = mini(int(p["xp"]), GameData.xp_for_level(MAX_PLAYER_LEVEL))
	Save.mark_dirty()
	return ups


func _apply_level_reward(level: int) -> Dictionary:
	var r: Dictionary = GameData.level_rewards(level)
	var parts: Array = []
	var coins := int(r["coins"])
	if coins > 0:
		Save.add_coins(coins)
		parts.append("+%s Goo" % GameData.format_int(coins))
	var tokens := int(r["tokens"])
	if tokens > 0:
		add_capsule_tokens(tokens)
		parts.append("+%d Capsule token%s" % [tokens, "s" if tokens > 1 else ""])
	var items: Array = []
	for it in r["items"]:
		if not Save.is_owned(it["kind"], it["id"]):
			_grant_item(it["kind"], it["id"])
			items.append(it)
			var item: Dictionary = GameData.get_item(it["kind"], it["id"])
			parts.append("%s %s" % [item.get("name", it["id"]), GameData.KIND_NAMES.get(it["kind"], "").to_lower()])
	if str(r["title"]) != "":
		parts.append("Title: %s" % r["title"])
	var info := {"level": level, "reward_text": "  ·  ".join(parts), "coins": coins, "tokens": tokens,
		"items": items, "title": str(r["title"])}
	level_up.emit(info)
	return info


## Rewards waiting at the next level (for the menu / results "next reward" preview).
func next_level_reward_text() -> String:
	var lvl := int(get_level_info()["level"]) + 1
	var r: Dictionary = GameData.level_rewards(lvl)
	var items: Array = r["items"]
	if items.size() > 0:
		var it: Dictionary = GameData.get_item(items[0]["kind"], items[0]["id"])
		return "%s %s" % [it.get("name", ""), GameData.KIND_NAMES.get(items[0]["kind"], "").to_lower()]
	if int(r["tokens"]) > 0:
		return "Capsule token + %d Goo" % int(r["coins"])
	return "%d Goo" % int(r["coins"])


## For the menu's XP-bar tick-up: what the menu showed last time ({"level","xp"}), then mark current as seen.
func consume_seen_level() -> Dictionary:
	var p: Dictionary = Save.data["player"]
	var seen := {"level": int(p.get("seen_level", p.get("level", 1))), "xp": int(p.get("seen_xp", p.get("xp", 0)))}
	if seen["level"] != int(p["level"]) or seen["xp"] != int(p["xp"]):
		p["seen_level"] = int(p["level"])
		p["seen_xp"] = int(p["xp"])
		Save.mark_dirty()
	return seen


# ================================================================================================ goal ladder

## {"score": int, "text": String, "reward": int} — the next round-number score target above the best.
func get_next_goal() -> Dictionary:
	var claimed := int(Save.data["goals"].get("claimed", 0))
	var rung := GameData.goal_above(maxi(Save.best_score, claimed))
	return {"score": rung, "text": "Score %s" % GameData.format_int(rung), "reward": GameData.goal_reward(rung)}


func _claim_goals(score: int) -> Array:
	_ensure_meta()
	var g: Dictionary = Save.data["goals"]
	var claimed := int(g.get("claimed", 0))
	var out: Array = []
	var rung := GameData.goal_above(claimed)
	while rung <= score:
		var rw := GameData.goal_reward(rung)
		Save.add_coins(rw)
		out.append({"score": rung, "reward": rw})
		claimed = rung
		rung = GameData.goal_above(rung)
	if out.size() > 0:
		g["claimed"] = claimed
		Save.data["stats"]["goals_beaten"] = int(Save.data["stats"].get("goals_beaten", 0)) + out.size()
		Save.mark_dirty()
	return out


# ================================================================================================ goo capsule

func capsule_price() -> int:
	return GameData.CAPSULE_PRICE


func capsule_tokens() -> int:
	return int(Save.data.get("capsule", {}).get("tokens", 0))


func add_capsule_tokens(n: int) -> void:
	var c: Dictionary = Save.data["capsule"]
	c["tokens"] = maxi(int(c.get("tokens", 0)) + n, 0)
	Save.mark_dirty()


## Locked items the capsule can give: coin items + capsule exclusives (never achievement/level/score rewards).
func capsule_pool() -> Array:
	var out: Array = []
	for k in GameData.KINDS:
		for it in GameData.items(k):
			var u := str(it["unlock"])
			if (u == "coins" or u == "capsule") and not Save.is_owned(k, it["id"]):
				out.append({"kind": k, "id": it["id"], "rarity": it["rarity"]})
	return out


## Odds in percent per rarity for the current pool (rarities with nothing left are removed and renormalised).
func capsule_odds() -> Dictionary:
	var have := {}
	for e in capsule_pool():
		have[e["rarity"]] = true
	var total := 0.0
	for r in GameData.CAPSULE_ODDS:
		if have.has(r):
			total += float(GameData.CAPSULE_ODDS[r])
	var out := {}
	for r in GameData.RARITIES:
		if have.has(r) and total > 0.0:
			out[r] = float(GameData.CAPSULE_ODDS[r]) * 100.0 / total
	return out


func can_open_capsule(use_token: bool = false) -> bool:
	if capsule_pool().is_empty():
		return false
	return capsule_tokens() > 0 if use_token else Save.coins >= capsule_price()


## Opens a capsule paid with coins (or a token). Never a duplicate: picks a random LOCKED item, rarity-weighted.
## Returns {"kind","id","rarity","name","paid": "coins"|"token","pity": bool} or {} if it can't be opened.
func open_capsule(use_token: bool = false) -> Dictionary:
	if not can_open_capsule(use_token):
		return {}
	var pool := capsule_pool()
	var c: Dictionary = Save.data["capsule"]
	var pity := int(c.get("pity", 0)) >= GameData.CAPSULE_PITY - 1
	var odds := capsule_odds()
	if pity and (odds.has("epic") or odds.has("legendary")):
		odds.erase("common")
		odds.erase("rare")
	else:
		pity = false
	var total := 0.0
	for r in odds:
		total += float(odds[r])
	var roll := _rng.randf() * total
	var rarity: String = odds.keys()[odds.size() - 1]
	for r in odds:
		roll -= float(odds[r])
		if roll <= 0.0:
			rarity = r
			break
	var cands: Array = []
	for e in pool:
		if e["rarity"] == rarity:
			cands.append(e)
	var pick: Dictionary = cands[_rng.randi() % cands.size()]
	# pay
	if use_token:
		c["tokens"] = int(c["tokens"]) - 1
	elif not Save.spend_coins(capsule_price()):
		return {}
	c["opened"] = int(c.get("opened", 0)) + 1
	c["pity"] = 0 if (rarity == "epic" or rarity == "legendary") else int(c.get("pity", 0)) + 1
	var s: Dictionary = Save.data["stats"]
	s["capsules_opened"] = int(s.get("capsules_opened", 0)) + 1
	Save.own(pick["kind"], pick["id"])
	item_unlocked.emit(pick["kind"], pick["id"])
	if not _in_run:
		_run_achievements = []
		_run_unlocks = []
	_check_achievements(false)
	_check_collector()
	Save.mark_dirty(true)
	var it: Dictionary = GameData.get_item(pick["kind"], pick["id"])
	return {"kind": pick["kind"], "id": pick["id"], "rarity": rarity, "name": it.get("name", pick["id"]),
		"paid": "token" if use_token else "coins", "pity": pity}


# ================================================================================================ v1.2 helpers

func _now() -> int:
	return time_override if time_override >= 0 else int(Time.get_unix_time_from_system())


func _today_number() -> int:
	return _day_number(_today())


## Monday-based week index of a day number (unix day 0 was a Thursday).
static func week_of(day_number: int) -> int:
	return floori(float(day_number + 3) / 7.0)


func _profile() -> Dictionary:
	return Save.section("profile")


# ---------------------------------------------------------------- adventure (agent A), guarded

const ADVENTURE_DATA := "res://scripts/adventure/adventure_data.gd"
var _adv_checked := false
var _adv_script: GDScript = null


func _adventure_script() -> GDScript:
	if not _adv_checked:
		_adv_checked = true
		if ResourceLoader.exists(ADVENTURE_DATA):
			var sc = load(ADVENTURE_DATA)
			if sc is GDScript:
				for m in (sc as GDScript).get_script_method_list():
					if str(m.get("name", "")) == "total_stars":
						_adv_script = sc
						break
	return _adv_script


## True when Adventure mode (agent A's adventure_data.gd with total_stars()) is present.
func adventure_available() -> bool:
	return _adventure_script() != null


## Total adventure stars, or -1 when Adventure mode is not available.
func adventure_total_stars() -> int:
	var sc := _adventure_script()
	if sc == null:
		return -1
	return int(sc.call("total_stars"))


# ---------------------------------------------------------------- meta events (outside the run tally)

## Events that happen outside the per-run tally (chests, pass tiers) or that adventure reports at any time
## (level_clear, stars, boss): stats, weekly challenges, "total" missions, achievements, pass XP.
func _meta_event(ev: String, n: int = 1) -> void:
	if n <= 0 or Save.data.is_empty():
		return
	var s: Dictionary = Save.data["stats"]
	match ev:
		"level_clear":
			s["total_level_clears"] = int(s.get("total_level_clears", 0)) + n
			_pass_queue += int(GameData.PASS_XP["level_clear"]) * n
		"stars":
			s["total_stars"] = int(s.get("total_stars", 0)) + n
			_pass_queue += int(GameData.PASS_XP["star"]) * n
		"boss":
			s["total_bosses"] = int(s.get("total_bosses", 0)) + n
			_pass_queue += int(GameData.PASS_XP["boss"]) * n
		"chest":
			s["chests_opened"] = int(s.get("chests_opened", 0)) + n
		"pass_tier":
			s["pass_tiers"] = int(s.get("pass_tiers", 0)) + n
	_weekly_add(ev, n)
	for m in _missions():
		if bool(m["done"]):
			continue
		var tmpl := GameData.mission_template(m["tid"])
		if str(tmpl.get("event", "")) != ev or str(tmpl.get("kind", "")) != "total":
			continue
		m["progress"] = mini(int(m["progress"]) + n, int(m["target"]))
		var ser := int(m["serial"])
		if _run_start.has(ser):
			_run_start[ser] = int(_run_start[ser]) + n
		if int(m["progress"]) >= int(m["target"]):
			_complete_mission(m, true)
	if ev == "stars":
		_sync_star_chests(true)
	_check_achievements(_in_run)
	Save.mark_dirty()
	_flush_pass_xp()
	meta_changed.emit()


# ================================================================================================ rewards

## Grants a reward. Keys (all optional): "coins", "tokens" (capsule tokens), "xp" (player XP), "pass_xp",
## "item": {"kind","id"} (duplicates are refunded in coins), "chest": "common|rare|epic" / "chests": [types]
## (added to the chest inventory), "notify": false to skip the unlock card / toasts.
## Returns {"coins": int (incl. duplicate refund), "tokens", "xp", "level_ups": Array, "pass_xp", "pass_tiers": Array,
##   "item": {"kind","id","name","rarity"} or {}, "item_new": bool, "dupe_coins": int, "chests": Array, "text": String}
func grant_reward(r: Dictionary) -> Dictionary:
	return _apply_reward(r, bool(r.get("notify", true)))


func _apply_reward(r: Dictionary, notify: bool) -> Dictionary:
	var out := {"coins": 0, "tokens": 0, "xp": 0, "level_ups": [], "pass_xp": 0, "pass_tiers": [], "item": {},
		"item_new": false, "dupe_coins": 0, "chests": [], "text": GameData.reward_label(r)}
	if Save.data.is_empty():
		return out
	var coins := maxi(int(r.get("coins", 0)), 0)
	if coins > 0:
		Save.add_coins(coins)
		out["coins"] = coins
	var tokens := maxi(int(r.get("tokens", 0)), 0)
	if tokens > 0:
		add_capsule_tokens(tokens)
		out["tokens"] = tokens
	if r.get("item") is Dictionary and not (r["item"] as Dictionary).is_empty():
		var kind := str(r["item"].get("kind", ""))
		var id := str(r["item"].get("id", ""))
		if GameData.has_item(kind, id):
			var it: Dictionary = GameData.get_item(kind, id)
			out["item"] = {"kind": kind, "id": id, "name": it["name"], "rarity": it["rarity"]}
			if not Save.is_owned(kind, id):
				out["item_new"] = true
				if notify:
					_grant_item(kind, id)
				else:
					Save.own(kind, id)
					item_unlocked.emit(kind, id)
					_check_collector()
				_check_achievements(_in_run)
			else:
				var dupe := int(GameData.CHEST_DUPE_COINS.get(str(it["rarity"]), 40))
				Save.add_coins(dupe)
				out["dupe_coins"] = dupe
				out["coins"] = int(out["coins"]) + dupe
	var chests: Array = []
	if r.has("chest"):
		chests.append(str(r["chest"]))
	if r.get("chests") is Array:
		chests.append_array(r["chests"])
	var inv: Dictionary = _chests()["inv"]
	for t in chests:
		var ts := str(t)
		if GameData.CHESTS.has(ts):
			inv[ts] = int(inv.get(ts, 0)) + 1
			(out["chests"] as Array).append(ts)
	var xp := maxi(int(r.get("xp", 0)), 0)
	if xp > 0:
		out["xp"] = xp
		out["level_ups"] = add_xp(xp)
		_check_achievements(_in_run)
		if notify and not _in_run:
			for u in out["level_ups"]:
				Notify.level_up(int(u["level"]), str(u["reward_text"]))
	var pxp := maxi(int(r.get("pass_xp", 0)), 0)
	if pxp > 0:
		out["pass_xp"] = pxp
		out["pass_tiers"] = add_pass_xp(pxp)
	Save.mark_dirty()
	meta_changed.emit()
	return out


# ================================================================================================ goo pass

func current_season() -> int:
	return maxi(floori(float(_today_number() - _day_number(GameData.SEASON_EPOCH)) / float(GameData.SEASON_DAYS)), 0)


static func pass_tier_of(xp: int) -> int:
	return clampi(xp / GameData.PASS_TIER_XP, 0, GameData.PASS_TIERS)


func _pass() -> Dictionary:
	var p := Save.section("pass")
	var season := current_season()
	if not p.has("season"):
		p["season"] = season
		p["xp"] = 0
		p["claimed"] = []
	elif int(p["season"]) != season:
		_rollover_pass(p, season)
	if not (p.get("claimed") is Array):
		p["claimed"] = []
	return p


## New season: rewards reached but never claimed are delivered automatically, then the track resets.
func _rollover_pass(p: Dictionary, season: int) -> void:
	var old := int(p["season"])
	var reached := pass_tier_of(int(p.get("xp", 0)))
	var claimed: Array = p.get("claimed", []) if p.get("claimed") is Array else []
	var given := 0
	p["season"] = season
	p["xp"] = 0
	p["claimed"] = []
	for t in range(1, reached + 1):
		if not claimed.has(t):
			_apply_reward(GameData.pass_reward(old, t), false)
			given += 1
	if given > 0:
		_profile()["pass_rollover"] = {"season": old, "tiers": given}
	Save.mark_dirty()


## {"season","number","name","color","skin","hat","tier","max","xp","tier_xp","xp_in_tier","claimed": Array[int],
##  "claimable": int, "days_left": int}
func pass_info() -> Dictionary:
	if Save.data.is_empty():
		return {}
	var p := _pass()
	var xp := int(p["xp"])
	var tier := pass_tier_of(xp)
	var season := int(p["season"])
	var si := GameData.season_info(season)
	var claimed: Array = p["claimed"]
	var claimable := 0
	for t in range(1, tier + 1):
		if not claimed.has(t):
			claimable += 1
	var start := _day_number(GameData.SEASON_EPOCH) + season * GameData.SEASON_DAYS
	var out := si.duplicate()
	out.merge({"season": season, "tier": tier, "max": GameData.PASS_TIERS, "xp": xp, "tier_xp": GameData.PASS_TIER_XP,
		"xp_in_tier": GameData.PASS_TIER_XP if tier >= GameData.PASS_TIERS else xp - tier * GameData.PASS_TIER_XP,
		"claimed": claimed.duplicate(), "claimable": claimable,
		"days_left": maxi(start + GameData.SEASON_DAYS - _today_number(), 1)}, true)
	return out


func pass_reward(tier: int) -> Dictionary:
	return GameData.pass_reward(int(_pass()["season"]), tier)


## Adds pass XP; returns the tiers newly reached.
func add_pass_xp(amount: int) -> Array:
	var out: Array = []
	if amount <= 0 or Save.data.is_empty():
		return out
	var p := _pass()
	var before := pass_tier_of(int(p["xp"]))
	p["xp"] = int(p["xp"]) + amount
	var after := pass_tier_of(int(p["xp"]))
	if _in_run:
		_run_pass_xp += amount
	for t in range(before + 1, after + 1):
		out.append(t)
	Save.mark_dirty()
	if out.is_empty():
		return out
	var s: Dictionary = Save.data["stats"]
	s["best_pass_tier"] = maxi(int(s.get("best_pass_tier", 0)), after)
	for t in out:
		if _in_run:
			_run_pass_tiers.append(t)
		pass_tier_reached.emit(int(t))
	if Notify.has_method("pass_tier"):
		Notify.pass_tier(after, GameData.reward_label(GameData.pass_reward(int(p["season"]), after)))
	_meta_event("pass_tier", out.size())
	return out


func _flush_pass_xp() -> void:
	if _flushing:
		return
	_flushing = true
	var guard := 0
	while _pass_queue > 0 and guard < 32:
		var amt := _pass_queue
		_pass_queue = 0
		add_pass_xp(amt)
		guard += 1
	_flushing = false


func can_claim_pass_tier(tier: int) -> bool:
	if Save.data.is_empty():
		return false
	var p := _pass()
	return tier >= 1 and tier <= pass_tier_of(int(p["xp"])) and not (p["claimed"] as Array).has(tier)


## Claims one reached tier. Returns the grant summary + {"tier","reward"} ({} if not claimable).
func claim_pass_tier(tier: int) -> Dictionary:
	if not can_claim_pass_tier(tier):
		return {}
	var p := _pass()
	(p["claimed"] as Array).append(tier)
	var r := GameData.pass_reward(int(p["season"]), tier)
	var res := _apply_reward(r, false)
	res["tier"] = tier
	res["reward"] = r
	Save.mark_dirty(true)
	return res


func claim_all_pass() -> Array:
	var out: Array = []
	var tier := int(pass_info().get("tier", 0))
	for t in range(1, tier + 1):
		if can_claim_pass_tier(t):
			out.append(claim_pass_tier(t))
	return out


## {"season","tiers"} when rewards of the previous season were auto-delivered (shown once), else {}.
func consume_pass_rollover() -> Dictionary:
	var pr := _profile()
	var r = pr.get("pass_rollover", {})
	if r is Dictionary and not (r as Dictionary).is_empty():
		pr["pass_rollover"] = {}
		Save.mark_dirty()
		return r
	return {}


# ================================================================================================ chests

func _chests() -> Dictionary:
	var c := Save.section("chests")
	if not c.has("anchor"):
		c["anchor"] = _now()
		c["stored"] = 1
		c["opened"] = 0
		c["star_claimed"] = 0
	if not (c.get("inv") is Dictionary):
		c["inv"] = {"common": 0, "rare": 0, "epic": 0}
	return c


func _update_free(c: Dictionary) -> void:
	var now := _now()
	var stored := int(c.get("stored", 0))
	if stored >= GameData.FREE_CHEST_MAX:
		c["stored"] = GameData.FREE_CHEST_MAX
		c["anchor"] = now
		return
	var elapsed := now - int(c["anchor"])
	if elapsed < 0:
		c["anchor"] = now
		return
	var n := elapsed / GameData.FREE_CHEST_SECONDS
	if n > 0:
		stored += n
		c["anchor"] = int(c["anchor"]) + n * GameData.FREE_CHEST_SECONDS
		if stored >= GameData.FREE_CHEST_MAX:
			stored = GameData.FREE_CHEST_MAX
			c["anchor"] = now
		c["stored"] = stored
		Save.mark_dirty()


func free_chests_ready() -> int:
	if Save.data.is_empty():
		return 0
	var c := _chests()
	_update_free(c)
	return int(c["stored"])


## Seconds until the next free chest (0 when storage is full).
func free_chest_seconds_left() -> int:
	var c := _chests()
	_update_free(c)
	if int(c["stored"]) >= GameData.FREE_CHEST_MAX:
		return 0
	return maxi(GameData.FREE_CHEST_SECONDS - (_now() - int(c["anchor"])), 0)


## {"common": n, "rare": n, "epic": n}
func chest_inventory() -> Dictionary:
	_sync_star_chests(false)
	return (_chests()["inv"] as Dictionary).duplicate()


func chest_inventory_count() -> int:
	var n := 0
	var inv := chest_inventory()
	for t in inv:
		n += int(inv[t])
	return n


## Pure roll of a chest's contents (no state change): {"coins","tokens","rarity" ("" = no item),"item": {"kind","id"}}
func roll_chest(type: String, rng: RandomNumberGenerator) -> Dictionary:
	var def: Dictionary = GameData.CHESTS.get(type, GameData.CHESTS["common"])
	var cr: Array = def["coins"]
	var coins := int(round(rng.randi_range(int(cr[0]), int(cr[1])) / 5.0)) * 5
	var tokens := 1 if rng.randf() < float(def["token"]) else 0
	if type == "epic" and rng.randf() < 0.5:
		tokens += 1
	var out := {"coins": coins, "tokens": tokens, "rarity": "", "item": {}}
	if rng.randf() >= float(def["item"]):
		return out
	# rarity among the rarities that have chest items at all
	var odds: Dictionary = def["odds"]
	var by_r := {}
	for k in GameData.KINDS:
		for it in GameData.items(k):
			var u := str(it["unlock"])
			if u == "coins" or u == "capsule":
				if not by_r.has(it["rarity"]):
					by_r[it["rarity"]] = []
				by_r[it["rarity"]].append({"kind": k, "id": it["id"]})
	var total := 0.0
	for r in odds:
		if by_r.has(r):
			total += float(odds[r])
	if total <= 0.0:
		return out
	var roll := rng.randf() * total
	var rarity := ""
	for r in odds:
		if not by_r.has(r):
			continue
		roll -= float(odds[r])
		rarity = r
		if roll <= 0.0:
			break
	var cands: Array = by_r[rarity]
	var locked: Array = []
	for e in cands:
		if not Save.is_owned(e["kind"], e["id"]):
			locked.append(e)
	var pool := locked if locked.size() > 0 and rng.randf() < 0.75 else cands
	out["rarity"] = rarity
	out["item"] = pool[rng.randi() % pool.size()]
	return out


func _open_chest(type: String, source: String) -> Dictionary:
	var roll := roll_chest(type, _rng)
	var r := {"coins": int(roll["coins"]), "tokens": int(roll["tokens"])}
	if not (roll["item"] as Dictionary).is_empty():
		r["item"] = roll["item"]
	var res := _apply_reward(r, false)
	var c := _chests()
	c["opened"] = int(c.get("opened", 0)) + 1
	res["type"] = type
	res["source"] = source
	res["name"] = str(GameData.CHESTS[type]["name"])
	res["base_coins"] = int(roll["coins"])
	_meta_event("chest", 1)
	Save.mark_dirty(true)
	return res


## Opens a ready free chest (type rolled with FREE_CHEST_ODDS). {} if none is ready.
func open_free_chest() -> Dictionary:
	if free_chests_ready() <= 0:
		return {}
	var c := _chests()
	if int(c["stored"]) >= GameData.FREE_CHEST_MAX:
		c["anchor"] = _now()
	c["stored"] = int(c["stored"]) - 1
	var roll := _rng.randf() * 100.0
	var type := "common"
	for t in GameData.FREE_CHEST_ODDS:
		roll -= float(GameData.FREE_CHEST_ODDS[t])
		if roll <= 0.0:
			type = t
			break
	return _open_chest(type, "free")


## Opens a chest from the inventory (pass / weekly / star / comeback chests).
func open_chest(type: String) -> Dictionary:
	var inv: Dictionary = _chests()["inv"]
	if int(inv.get(type, 0)) <= 0:
		return {}
	inv[type] = int(inv[type]) - 1
	return _open_chest(type, "inventory")


func chest_price(type: String) -> int:
	return int(GameData.CHESTS.get(type, GameData.CHESTS["common"])["price"])


## Buys and opens a chest with coins. {} if not affordable.
func buy_chest(type: String) -> Dictionary:
	if not GameData.CHESTS.has(type) or not Save.spend_coins(chest_price(type)):
		return {}
	return _open_chest(type, "shop")


## Adventure star milestones -> chests in the inventory. Returns how many were added.
func _sync_star_chests(notify: bool) -> int:
	var total := adventure_total_stars()
	if total <= 0 or Save.data.is_empty():
		return 0
	var c := _chests()
	var milestones := total / GameData.STAR_CHEST_STEP
	var claimed := int(c.get("star_claimed", 0))
	var added := 0
	var inv: Dictionary = c["inv"]
	while claimed < milestones:
		claimed += 1
		var type := "epic" if claimed % 5 == 0 else "rare"
		inv[type] = int(inv.get(type, 0)) + 1
		added += 1
		if notify:
			Notify.toast("Star chest! %d stars reached" % (claimed * GameData.STAR_CHEST_STEP), GameData.CHESTS[type]["color"], "chest")
	if added > 0:
		c["star_claimed"] = claimed
		Save.mark_dirty()
	return added


## {"stars": int (-1 = no adventure), "next": stars needed for the next star chest, "type": its chest type}
func next_star_chest() -> Dictionary:
	var total := adventure_total_stars()
	var claimed := int(_chests().get("star_claimed", 0))
	return {"stars": total, "next": (claimed + 1) * GameData.STAR_CHEST_STEP, "type": "epic" if (claimed + 1) % 5 == 0 else "rare"}


# ================================================================================================ power-ups

func powerup_level(id: String) -> int:
	if Save.data.is_empty():
		return 0
	return clampi(int(Save.section("powerups").get(id, 0)), 0, GameData.POWERUP_MAX)


## Coins for the next level, or -1 when maxed / unknown.
func powerup_upgrade_cost(id: String) -> int:
	if GameData.powerup_info(id).is_empty():
		return -1
	var lvl := powerup_level(id)
	if lvl >= GameData.POWERUP_MAX:
		return -1
	return int(GameData.POWERUP_COSTS[lvl])


func upgrade_powerup(id: String) -> bool:
	var cost := powerup_upgrade_cost(id)
	if cost < 0 or not Save.spend_coins(cost):
		return false
	var lvl := powerup_level(id) + 1
	Save.section("powerups")[id] = lvl
	var s: Dictionary = Save.data["stats"]
	s["best_powerup_level"] = maxi(int(s.get("best_powerup_level", 0)), lvl)
	_check_achievements(false)
	Save.mark_dirty(true)
	meta_changed.emit()
	return true


# ================================================================================================ weekly challenges

func current_week() -> int:
	return week_of(_today_number())


func _weekly() -> Dictionary:
	var w := Save.section("weekly")
	var wk := current_week()
	if int(w.get("week", -99999)) != wk or not (w.get("list") is Array) or (w["list"] as Array).size() != 3:
		w["week"] = wk
		w["list"] = _gen_weekly(wk)
		Save.mark_dirty()
	return w


func _gen_weekly(wk: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = ("squish-weekly-%d" % wk).hash()
	var pool: Array = []
	var adv := adventure_available()
	for t in GameData.WEEKLY:
		if bool(t.get("needs_adventure", false)) and not adv:
			continue
		pool.append(t)
	var out: Array = []
	for slot in 3:
		if pool.is_empty():
			break
		var t: Dictionary = pool[rng.randi() % pool.size()]
		pool.erase(t)
		var targets: Array = t["targets"]
		out.append({"tid": t["id"], "target": int(targets[1 if slot == 2 else 0]), "progress": 0, "claimed": false})
	return out


func _weekly_add(ev: String, n: int) -> void:
	if n <= 0 or Save.data.is_empty():
		return
	var changed := false
	for e in _weekly()["list"]:
		if bool(e["claimed"]) or int(e["progress"]) >= int(e["target"]):
			continue
		if str(GameData.weekly_template(str(e["tid"])).get("event", "")) == ev:
			e["progress"] = mini(int(e["progress"]) + n, int(e["target"]))
			changed = true
	if changed:
		Save.mark_dirty()


## [{"index","id","desc","icon","progress","target","done","claimed","reward": Dictionary,"reward_text"}]
func get_weekly() -> Array:
	var out: Array = []
	if Save.data.is_empty():
		return out
	var list: Array = _weekly()["list"]
	for i in list.size():
		var e: Dictionary = list[i]
		var t := GameData.weekly_template(str(e["tid"]))
		var r: Dictionary = GameData.WEEKLY_REWARDS[mini(i, GameData.WEEKLY_REWARDS.size() - 1)]
		out.append({"index": i, "id": e["tid"], "desc": str(t.get("desc", "%s")) % GameData.format_int(int(e["target"])),
			"icon": t.get("icon", "star"), "progress": int(e["progress"]), "target": int(e["target"]),
			"done": int(e["progress"]) >= int(e["target"]), "claimed": bool(e["claimed"]), "reward": r,
			"reward_text": GameData.reward_label(r), "hard": i == 2})
	return out


func weekly_seconds_left() -> int:
	var today := _today_number()
	var next_monday := (current_week() + 1) * 7 - 3
	return maxi(next_monday - today - 1, 0) * 86400 + seconds_to_midnight()


func claim_weekly(index: int) -> Dictionary:
	var list: Array = _weekly()["list"]
	if index < 0 or index >= list.size():
		return {}
	var e: Dictionary = list[index]
	if bool(e["claimed"]) or int(e["progress"]) < int(e["target"]):
		return {}
	e["claimed"] = true
	var s: Dictionary = Save.data["stats"]
	s["weekly_completed"] = int(s.get("weekly_completed", 0)) + 1
	var res := _apply_reward(GameData.WEEKLY_REWARDS[mini(index, GameData.WEEKLY_REWARDS.size() - 1)], false)
	_check_achievements(false)
	Save.mark_dirty(true)
	meta_changed.emit()
	return res


# ================================================================================================ titles

## [{"id","name","unlocked","ach","ach_name","ach_desc","equipped"}]
func titles() -> Array:
	var out: Array = []
	var got: Dictionary = Save.data.get("achievements", {})
	var cur := str(current_title()["id"])
	for t in GameData.TITLES:
		var ach := str(t[2])
		var a := GameData.achievement_info(ach)
		out.append({"id": t[0], "name": t[1], "unlocked": ach == "" or got.has(ach), "ach": ach,
			"ach_name": a.get("name", ""), "ach_desc": a.get("desc", ""), "equipped": t[0] == cur})
	return out


func current_title() -> Dictionary:
	var id := str(_profile().get("title", "rookie")) if not Save.data.is_empty() else "rookie"
	var info := GameData.title_info(id)
	if info["ach"] != "" and not (Save.data.get("achievements", {}) as Dictionary).has(info["ach"]):
		info = GameData.title_info("rookie")
	return info


func set_title(id: String) -> bool:
	for t in titles():
		if t["id"] == id and t["unlocked"]:
			_profile()["title"] = id
			Save.mark_dirty()
			meta_changed.emit()
			return true
	return false


func unlocked_title_count() -> int:
	var n := 0
	for t in titles():
		if t["unlocked"]:
			n += 1
	return n


# ================================================================================================ comeback & streak shields

## Records today's visit; flags a comeback gift after >= COMEBACK_MIN_DAYS days away (call on app start / menu).
func check_comeback() -> void:
	if Save.data.is_empty():
		return
	var pr := _profile()
	var today := _today_number()
	var last := int(pr.get("last_seen_day", -1))
	if last < 0 and int(Save.data.get("saved_at", 0)) > 0 and int(Save.data["stats"].get("games_played", 0)) > 0:
		last = floori(float(Save.data["saved_at"]) / 86400.0)   # v1.1 saves: last time the game wrote its save
	var cb = pr.get("comeback", {})
	if last >= 0 and today - last >= GameData.COMEBACK_MIN_DAYS and not (cb is Dictionary and not (cb as Dictionary).is_empty()):
		pr["comeback"] = {"days": today - last}
		meta_changed.emit()
	if last != today:
		pr["last_seen_day"] = today
		Save.mark_dirty()


static func comeback_reward(days: int) -> Dictionary:
	return {"coins": 100 + 25 * mini(days, 14), "chest": "epic" if days >= 14 else "rare", "pass_xp": 100}


## {"days","reward"} or {}
func comeback_pending() -> Dictionary:
	if Save.data.is_empty():
		return {}
	var cb = _profile().get("comeback", {})
	if cb is Dictionary and not (cb as Dictionary).is_empty():
		var d := int(cb.get("days", GameData.COMEBACK_MIN_DAYS))
		return {"days": d, "reward": comeback_reward(d)}
	return {}


func claim_comeback() -> Dictionary:
	var p := comeback_pending()
	if p.is_empty():
		return {}
	_profile()["comeback"] = {}
	var s: Dictionary = Save.data["stats"]
	s["comebacks"] = int(s.get("comebacks", 0)) + 1
	var res := _apply_reward(p["reward"], false)
	res["days"] = p["days"]
	Save.mark_dirty(true)
	return res


func _shield_free(kind: String, missed_day: int) -> bool:
	return int(_profile().get("shield_" + kind, -99999)) != week_of(missed_day)


func _use_shield(kind: String, missed_day: int) -> void:
	_profile()["shield_" + kind] = week_of(missed_day)
	Save.mark_dirty()
	Notify.toast("Streak shield used: your streak is safe!", Color("5ab8ff"), "shield")


## Is this week's free missed day ("login" calendar or "daily" challenge streak) still available?
func streak_shield_ready(kind: String) -> bool:
	return _shield_free(kind, _today_number())


# ================================================================================================ shop: daily deals

func _shop() -> Dictionary:
	var sh := Save.section("shop")
	var today := _today_number()
	if int(sh.get("day", -99999)) != today or not (sh.get("deals") is Array):
		sh["day"] = today
		sh["deals"] = _gen_deals(today)
		Save.mark_dirty()
	return sh


func _gen_deals(day: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = ("squish-deals-%d" % day).hash()
	var hats: Array = []
	var others: Array = []
	for k in ["hat", "skin", "eyes", "trail", "effect"]:
		for it in GameData.items(k):
			var u := str(it["unlock"])
			if (u == "coins" or u == "capsule") and not Save.is_owned(k, it["id"]):
				(hats if k == "hat" else others).append({"kind": k, "id": it["id"]})
	var picks: Array = []
	if hats.size() > 0:
		picks.append(hats[rng.randi() % hats.size()])
		hats.erase(picks[0])
	var rest := others + hats
	while picks.size() < GameData.DEAL_COUNT and rest.size() > 0:
		var e: Dictionary = rest[rng.randi() % rest.size()]
		rest.erase(e)
		picks.append(e)
	var out: Array = []
	for e in picks:
		var it: Dictionary = GameData.get_item(e["kind"], e["id"])
		var base := int(it["price"]) if str(it["unlock"]) == "coins" else int(GameData.DEAL_BASE_PRICE.get(str(it["rarity"]), 1000))
		var off: int = [20, 25, 30, 40][rng.randi() % 4]
		var price := maxi(int(round(base * (1.0 - off / 100.0) / 5.0)) * 5, 5)
		out.append({"kind": e["kind"], "id": e["id"], "price": price, "was": base, "off": off})
	return out


## Today's 3 discounted cosmetics: [{"kind","id","price","was","off","owned"}]
func get_deals() -> Array:
	var out: Array = []
	if Save.data.is_empty():
		return out
	for d in _shop()["deals"]:
		var e: Dictionary = (d as Dictionary).duplicate()
		e["owned"] = Save.is_owned(str(e["kind"]), str(e["id"]))
		out.append(e)
	return out


func buy_deal(index: int) -> bool:
	var deals: Array = _shop()["deals"]
	if index < 0 or index >= deals.size():
		return false
	var d: Dictionary = deals[index]
	var kind := str(d["kind"])
	var id := str(d["id"])
	if Save.is_owned(kind, id) or not Save.spend_coins(int(d["price"])):
		return false
	Save.own(kind, id)
	item_unlocked.emit(kind, id)
	_check_collector()
	_check_achievements(false)
	Save.mark_dirty(true)
	meta_changed.emit()
	return true


# ================================================================================================ claimables

## Everything the menu marks with a notification dot.
## {"pass": int, "weekly": int, "chests": int (free ready + inventory), "free_chests": int, "daily": bool,
##  "comeback": bool, "new_items": int, "upgrades": int (affordable power-up upgrades)}
func claimables() -> Dictionary:
	if Save.data.is_empty():
		return {}
	var weekly := 0
	for w in get_weekly():
		if w["done"] and not w["claimed"]:
			weekly += 1
	var free := free_chests_ready()
	var upgrades := 0
	for p in GameData.POWERUPS:
		var cost := powerup_upgrade_cost(p[0])
		if cost > 0 and Save.coins >= cost:
			upgrades += 1
	return {"pass": int(pass_info().get("claimable", 0)), "weekly": weekly, "chests": free + chest_inventory_count(),
		"free_chests": free, "daily": can_claim_daily_reward() or not bool(get_daily_challenge()["completed"]),
		"comeback": not comeback_pending().is_empty(), "new_items": Save.new_count(), "upgrades": upgrades}
