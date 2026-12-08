extends Node
## Autoload "Progress" — stats, missions, achievements, daily challenge & daily login rewards, player level / XP,
## the high-score goal ladder and the Goo Capsule machine.
## All persistent state lives in Save.data ("stats", "missions", "achievements", "daily", "login", "player",
## "capsule", "goals"). Everything is earned by playing: there are no real-money purchases anywhere.

signal mission_completed(mission: Dictionary)
signal achievement_unlocked(achievement: Dictionary)
signal item_unlocked(kind: String, id: String)
## Emitted for every level gained (info = {"level","reward_text","coins","tokens","items","title"}).
signal level_up(info: Dictionary)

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


func _ready() -> void:
	_rng.randomize()
	_ensure_missions()
	_ensure_meta()
	if not Save.data_reset.is_connected(_on_data_reset):
		Save.data_reset.connect(_on_data_reset)
	# retroactive check (e.g. after an update added achievements); deferred so Notify is ready
	refresh_unlocks.call_deferred()


func _on_data_reset() -> void:
	_in_run = false
	_ensure_missions()
	_ensure_meta()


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
func track(event: String, amount: int = 1) -> void:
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


## End of run. run keys: mode, score, time (s), droplets, rares, multis, best_combo, splits, hits, distance (px),
## coins (earned in run), theme, death_cause (String), daily_objective_met (bool)
## v1.1 optional keys: near_misses, dashes, smashes, perfects, fevers, events (counts), zones (highest zone
## number reached, 1 = never left the first zone).
## Returns: {"coins_total": int, "new_best": bool, "best": int, "missions": Array[Dictionary],
##           "achievements": Array[Dictionary], "unlocks": Array[{"kind","id"}], "daily_reward": int,
##           "xp_gained": int, "xp_breakdown": Array[[label, xp]], "level": int (after the run),
##           "level_before": int, "xp_before": int, "xp_next_before": int, "xp": int, "xp_next": int,
##           "level_ups": Array[{"level","reward_text","coins","tokens","items","title"}],
##           "next_goal": {"score","text","reward"}, "goals_beaten": Array[{"score","reward"}], "goal_reward": int}
func end_run(run: Dictionary) -> Dictionary:
	if not _in_run:
		begin_run(str(run.get("mode", "endless")))
	var mode := str(run.get("mode", _run_mode))
	var score := int(run.get("score", 0))
	var t := float(run.get("time", 0.0))
	var run_coins := int(run.get("coins", 0))

	# --- reconcile live tracking with the authoritative run summary
	for ev in RUN_KEYS:
		var v := int(run.get(RUN_KEYS[ev], 0))
		if v > int(_run.get(ev, 0)):
			_run[ev] = v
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
	var cause := str(run.get("death_cause", ""))
	if cause != "":
		var dbc: Dictionary = s["deaths_by_cause"]
		dbc[cause] = int(dbc.get(cause, 0)) + 1
	var prev_best := Save.best_score
	var new_best := score > prev_best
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
			dd["streak"] = int(dd.get("streak", 0)) + 1 if last == today - 1 else 1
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

	# --- goal ladder (short-term score targets with a coin reward)
	var goals_beaten := _claim_goals(score)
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

	var completed: Array = _run_missions.duplicate()
	_refill_missions()
	_in_run = false
	Save.mark_dirty(true)
	var after := get_level_info()
	return {"coins_total": Save.coins, "new_best": new_best, "best": Save.best_score,
		"missions": completed, "achievements": _run_achievements.duplicate(), "unlocks": _run_unlocks.duplicate(),
		"daily_reward": daily_reward, "xp_gained": xp, "xp_breakdown": breakdown, "level": int(after["level"]),
		"xp": int(after["xp"]), "xp_next": int(after["xp_next"]), "level_before": int(before["level"]),
		"xp_before": int(before["xp"]), "xp_next_before": int(before["xp_next"]), "level_ups": level_ups,
		"next_goal": get_next_goal(), "goals_beaten": goals_beaten, "goal_reward": goal_reward}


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
	if not (live and _in_run):
		return base
	match stat:
		"best_score":
			return maxf(base, float(_run_max.get("score", 0)))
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
	var continuing := today == int(lg.get("last_day", -100)) + 1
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
	Save.mark_dirty(true)
	return {"day": day, "coins": coins, "item": item}


## Cheapest locked coin item (deterministic), preferring skins/eyes/trails.
func _pick_reward_item() -> Dictionary:
	var best := {}
	var best_price := 1 << 30
	for k in ["skin", "eyes", "trail", "effect", "theme"]:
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
