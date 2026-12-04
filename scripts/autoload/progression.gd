extends Node
## Autoload "Progress" — STUB (owner: meta agent). Stats, missions, achievements, daily challenge & daily rewards.

signal mission_completed(mission: Dictionary)
signal achievement_unlocked(achievement: Dictionary)
signal item_unlocked(kind: String, id: String)


## Start of a run. mode: "endless" | "daily".
func begin_run(_mode: String) -> void:
	pass


## Live run events (real-time mission progress + notifications). Events:
## "droplet", "rare", "multi", "heart", "split", "merge", "squeeze_pass", "bounce_pad", "safe_zone", "hit",
## "combo" (amount = current combo), "time" (amount = seconds survived, int), "score" (amount = current score),
## "no_hit_time" (amount = seconds since last hit, int), "milestone" (amount = score milestone reached)
func track(_event: String, _amount: int = 1) -> void:
	pass


## End of run. run keys: mode, score, time (s), droplets, rares, multis, best_combo, splits, hits, distance (px),
## coins (earned in run), theme, death_cause (String), daily_objective_met (bool)
## Returns: {"coins_total": int, "new_best": bool, "best": int, "missions": Array[Dictionary],
##           "achievements": Array[Dictionary], "unlocks": Array[{"kind","id"}], "daily_reward": int}
func end_run(run: Dictionary) -> Dictionary:
	return {"coins_total": int(run.get("coins", 0)), "new_best": false, "best": int(run.get("score", 0)),
		"missions": [], "achievements": [], "unlocks": [], "daily_reward": 0}


## {"date_key": "2026-12-04", "seed": int, "theme": String, "modifier": String, "modifier_name": String,
##  "objective": "score"|"droplets"|"time"|"combo"|"splits", "target": int, "desc": String, "reward": int,
##  "completed": bool}
func get_daily_challenge() -> Dictionary:
	return {"date_key": "", "seed": 1, "theme": "candy", "modifier": "none", "modifier_name": "", "objective": "score",
		"target": 1000, "desc": "", "reward": 100, "completed": false}


## Is the daily objective met by this (partial) run dict? (used live by the HUD)
func daily_objective_met(_run: Dictionary) -> bool:
	return false


func can_claim_daily_reward() -> bool:
	return false


## Returns {"day": int (1..7), "coins": int, "item": {"kind","id"} or {}}
func claim_daily_reward() -> Dictionary:
	return {}


func daily_reward_day() -> int:
	return 1


## [{"id","desc","progress","target","reward","done"}] — always 3 active missions
func get_active_missions() -> Array:
	return []


## [{"id","name","desc","unlocked": bool,"reward": int, "progress": int, "target": int}]
func get_achievements() -> Array:
	return []


## Flat dictionary of lifetime statistics (see meta agent spec).
func get_stats() -> Dictionary:
	return {}
