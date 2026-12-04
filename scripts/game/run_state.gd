extends RefCounted
## Pure run bookkeeping (no nodes): score, combo, multiplier, energy, HP, stats and milestones.
## The game screen feeds it events and reads the results; tests can drive it directly.

const COMBO_MILESTONES: Array[int] = [10, 25, 50, 100]

var mode := "endless"
var theme := "candy"
var modifier := "none"
var run_seed := 0

var time := 0.0                 ## seconds survived (game time, only while running)
var distance := 0.0             ## px scrolled
var drop_points := 0.0          ## droplet points (already multiplied)
var combo := 0
var best_combo := 0
var combo_timer := 0.0          ## seconds left before the combo breaks
var multi_timer := 0.0          ## seconds left of the 2x "multi" boost

var max_hp := Tuning.MAX_HP
var hp := Tuning.MAX_HP
var invuln := 0.0
var energy := Tuning.ENERGY_START
var split_cost := Tuning.SPLIT_COST

var droplets := 0
var rares := 0
var multis := 0
var hearts := 0
var splits := 0
var merges := 0
var hits := 0
var squeeze_passes := 0
var bounce_pads := 0
var coins_f := 0.0
var no_hit_time := 0.0
var death_cause := ""

var next_score_milestone := Tuning.SCORE_MILESTONE
var next_combo_milestone_idx := 0


func configure(p_mode: String, p_theme: String, p_modifier: String, p_seed: int) -> void:
	mode = p_mode
	theme = p_theme
	modifier = p_modifier
	run_seed = p_seed
	max_hp = 1 if modifier == "glass" else Tuning.MAX_HP
	hp = max_hp
	split_cost = 15.0 if modifier == "split_frenzy" else Tuning.SPLIT_COST
	energy = Tuning.ENERGY_START


func score() -> int:
	return int(floor(distance * Tuning.DISTANCE_SCORE_PER_PX + drop_points))


func multiplier() -> float:
	return minf(1.0 + 0.5 * floor(float(combo) / float(Tuning.COMBO_STEP)), Tuning.COMBO_MAX_MULT)


func multi_active() -> bool:
	return multi_timer > 0.0


func coins_earned() -> int:
	return int(floor(coins_f)) + score() / 250


func can_split() -> bool:
	return energy >= split_cost


func level() -> float:
	return minf(time / Tuning.LEVEL_SECONDS, float(Tuning.MAX_LEVEL))


## Value of the next combo milestone (10, 25, 50, 100, 150, 200, ...).
func combo_milestone_value(idx: int) -> int:
	if idx < COMBO_MILESTONES.size():
		return COMBO_MILESTONES[idx]
	return 100 + 50 * (idx - COMBO_MILESTONES.size() + 1)


## Register a droplet pickup. split = the player is currently split (+1 bonus combo per pickup).
## Returns {"points": int, "combo": int, "mult": float, "mult_up": bool, "milestone": int (0 = none),
##          "healed": bool, "energy": float}
func add_droplet(kind: String, split: bool) -> Dictionary:
	var gain := 2.0 if multi_active() else 1.0
	var old_mult := multiplier()
	combo += 2 if split else 1
	best_combo = maxi(best_combo, combo)
	combo_timer = Tuning.COMBO_WINDOW
	var mult := multiplier()
	var pts := float(Tuning.DROPLET_SCORE.get(kind, 10)) * mult * gain
	drop_points += pts
	var e := float(Tuning.DROPLET_ENERGY.get(kind, 4.0)) * gain
	energy = minf(Tuning.ENERGY_MAX, energy + e)
	coins_f += float(Tuning.DROPLET_COINS.get(kind, 0.2))
	droplets += 1
	var healed := false
	match kind:
		"rare":
			rares += 1
		"multi":
			multis += 1
			multi_timer = Tuning.MULTI_DURATION
		"heart":
			hearts += 1
			if hp < max_hp:
				hp += 1
				healed = true
	var milestone := 0
	while combo >= combo_milestone_value(next_combo_milestone_idx):
		milestone = combo_milestone_value(next_combo_milestone_idx)
		next_combo_milestone_idx += 1
	return {"points": int(round(pts)), "combo": combo, "mult": mult, "mult_up": mult > old_mult,
		"milestone": milestone, "healed": healed, "energy": e}


## Advance timers. running = the run clock is ticking (not in the "ready" state / dying).
## Returns {"combo_lost": int (combo value that just broke, 0 = none), "score_milestone": int (0 = none)}
func tick(dt: float, scroll_speed: float, running: bool) -> Dictionary:
	var out := {"combo_lost": 0, "score_milestone": 0}
	invuln = maxf(0.0, invuln - dt)
	multi_timer = maxf(0.0, multi_timer - dt)
	if not running:
		return out
	time += dt
	no_hit_time += dt
	distance += scroll_speed * dt
	if combo > 0:
		combo_timer -= dt
		if combo_timer <= 0.0:
			out.combo_lost = combo
			break_combo()
	var s := score()
	if s >= next_score_milestone:
		out.score_milestone = next_score_milestone
		while s >= next_score_milestone:
			next_score_milestone += Tuning.SCORE_MILESTONE
	return out


func break_combo() -> void:
	combo = 0
	combo_timer = 0.0
	next_combo_milestone_idx = 0


## Apply one point of damage. Returns false if ignored (invulnerable).
func take_hit() -> bool:
	if invuln > 0.0 or hp <= 0:
		return false
	hp -= 1
	hits += 1
	invuln = Tuning.INVULN_TIME
	no_hit_time = 0.0
	break_combo()
	return true


func add_energy(v: float) -> void:
	energy = clampf(energy + v, 0.0, Tuning.ENERGY_MAX)


## Current value for a daily objective type.
func objective_value(objective: String) -> int:
	match objective:
		"score":
			return score()
		"droplets":
			return droplets
		"time":
			return int(time)
		"combo":
			return best_combo
		"splits":
			return splits
	return 0


## Dictionary for Progress.end_run / Progress.daily_objective_met.
func to_run_dict() -> Dictionary:
	return {
		"mode": mode, "score": score(), "time": time, "droplets": droplets, "rares": rares, "multis": multis,
		"best_combo": best_combo, "splits": splits, "hits": hits, "distance": distance,
		"coins": coins_earned(), "theme": theme, "death_cause": death_cause, "daily_objective_met": false,
	}
