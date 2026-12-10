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

# --- overhaul: skill systems
const STREAK_TIMES: Array[float] = [0.0, 20.0, 45.0, 80.0, 120.0]   ## clean seconds per streak tier
const STREAK_MULTS: Array[float] = [1.0, 1.2, 1.5, 2.0, 2.5]
const FEVER_PER_DROPLET := 1.6
const FEVER_PER_NEAR_MISS := 10.0
const FEVER_PER_PERFECT := 18.0
const FEVER_PER_SMASH := 9.0
const PERFECT_SCORE := 120
const SMASH_SCORE := 60
const CLUTCH_SCORE := 500

var bonus_points := 0.0         ## near misses, perfects, smashes, streak/rush distance bonus, clutch
var fever := 0.0                ## 0..Tuning.FEVER_MAX meter
var fever_time := 0.0           ## > 0 while fever mode runs
var score_boost := 1.0          ## event multiplier (rush = 2)
var streak_time := 0.0          ## seconds of clean play (resets on hit)
var near_misses := 0
var dashes := 0
var smashes := 0
var perfects := 0
var fevers := 0
var zone := 0                   ## 0-based zone index reached
var events := 0
var clutches := 0
var bonus_coins := 0
# --- v1.2 powerups
var pw_mult := 1.0              ## "double" power-up: x2 score gains (bonus, distance, droplets) + droplet energy/coins
var powerups := 0               ## power-ups collected this run
var goals_done := 0             ## in-run micro goals completed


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
	return int(floor(distance * Tuning.DISTANCE_SCORE_PER_PX + drop_points + bonus_points))


func multiplier() -> float:
	return minf(1.0 + 0.5 * floor(float(combo) / float(Tuning.COMBO_STEP)), Tuning.COMBO_MAX_MULT)


func multi_active() -> bool:
	return multi_timer > 0.0


func fever_active() -> bool:
	return fever_time > 0.0


## 0..4 clean-play tier.
func streak_tier() -> int:
	var t := 0
	for i in STREAK_TIMES.size():
		if streak_time >= STREAK_TIMES[i]:
			t = i
	return t


func streak_mult() -> float:
	return STREAK_MULTS[streak_tier()]


## Multiplier applied to every bonus / droplet gain (streak x event boost).
func gain_mult() -> float:
	return streak_mult() * score_boost * pw_mult


## Adds fever charge (ignored while fever runs). Returns true when the meter just became full.
func add_fever(v: float) -> bool:
	if fever_active() or v <= 0.0:
		return false
	var was_full := fever >= Tuning.FEVER_MAX
	fever = minf(Tuning.FEVER_MAX, fever + v)
	return fever >= Tuning.FEVER_MAX and not was_full


func fever_ready() -> bool:
	return not fever_active() and fever >= Tuning.FEVER_MAX


func start_fever() -> void:
	fever = Tuning.FEVER_MAX
	fever_time = Tuning.FEVER_TIME
	fevers += 1


## Keeps a running combo from timing out (near misses / perfects / smashes).
func keep_combo_alive() -> void:
	if combo > 0:
		combo_timer = maxf(combo_timer, Tuning.COMBO_WINDOW)


func _bonus(base: float) -> int:
	var pts := base * multiplier() * gain_mult()
	bonus_points += pts
	return int(round(pts))


## Near miss: returns {"points": int, "fever_full": bool}
func add_near_miss() -> Dictionary:
	near_misses += 1
	keep_combo_alive()
	var pts := _bonus(float(Tuning.NEAR_MISS_SCORE))
	return {"points": pts, "fever_full": add_fever(FEVER_PER_NEAR_MISS)}


## Perfect squeeze (slot centre): +1 combo step, points, fever.
func add_perfect() -> Dictionary:
	perfects += 1
	combo += 1
	best_combo = maxi(best_combo, combo)
	combo_timer = Tuning.COMBO_WINDOW
	var pts := _bonus(float(PERFECT_SCORE))
	return {"points": pts, "fever_full": add_fever(FEVER_PER_PERFECT)}


## A dash / fever smash of an obstacle.
func add_smash() -> Dictionary:
	smashes += 1
	keep_combo_alive()
	var pts := _bonus(float(SMASH_SCORE))
	return {"points": pts, "fever_full": add_fever(FEVER_PER_SMASH)}


func add_clutch() -> int:
	clutches += 1
	var pts := float(CLUTCH_SCORE) * gain_mult()
	bonus_points += pts
	coins_f += 5.0
	return int(round(pts))


func coins_earned() -> int:
	return int(floor(coins_f)) + score() / 250 + bonus_coins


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
	if fever_active():
		gain = 3.0
	var old_mult := multiplier()
	combo += 2 if split else 1
	best_combo = maxi(best_combo, combo)
	combo_timer = Tuning.COMBO_WINDOW
	var mult := multiplier()
	var pts := float(Tuning.DROPLET_SCORE.get(kind, 10)) * mult * gain * gain_mult()
	drop_points += pts
	var e := float(Tuning.DROPLET_ENERGY.get(kind, 4.0)) * gain * pw_mult
	energy = minf(Tuning.ENERGY_MAX, energy + e)
	coins_f += float(Tuning.DROPLET_COINS.get(kind, 0.2)) * pw_mult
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
	var fever_full := add_fever(FEVER_PER_DROPLET * (1.5 if combo >= 10 else 1.0) * (2.0 if kind == "rare" else 1.0))
	var milestone := 0
	while combo >= combo_milestone_value(next_combo_milestone_idx):
		milestone = combo_milestone_value(next_combo_milestone_idx)
		next_combo_milestone_idx += 1
	return {"points": int(round(pts)), "combo": combo, "mult": mult, "mult_up": mult > old_mult,
		"milestone": milestone, "healed": healed, "energy": e, "fever_full": fever_full}


## Advance timers. running = the run clock is ticking (not in the "ready" state / dying).
## Returns {"combo_lost": int (combo value that just broke, 0 = none), "score_milestone": int (0 = none),
##          "fever_end": bool, "streak_up": int (new tier, 0 = none)}
func tick(dt: float, scroll_speed: float, running: bool) -> Dictionary:
	var out := {"combo_lost": 0, "score_milestone": 0, "fever_end": false, "streak_up": 0}
	invuln = maxf(0.0, invuln - dt)
	multi_timer = maxf(0.0, multi_timer - dt)
	if not running:
		return out
	if fever_time > 0.0:
		fever_time -= dt
		fever = Tuning.FEVER_MAX * clampf(fever_time / Tuning.FEVER_TIME, 0.0, 1.0)
		if fever_time <= 0.0:
			fever_time = 0.0
			fever = 0.0
			out.fever_end = true
	time += dt
	no_hit_time += dt
	var tier0 := streak_tier()
	streak_time += dt
	var tier1 := streak_tier()
	if tier1 > tier0:
		out.streak_up = tier1
	distance += scroll_speed * dt
	var gm := gain_mult()
	if gm > 1.0:
		bonus_points += scroll_speed * dt * Tuning.DISTANCE_SCORE_PER_PX * (gm - 1.0)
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
	streak_time = 0.0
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
		"near_misses": near_misses, "dashes": dashes, "smashes": smashes, "perfects": perfects, "fevers": fevers,
		"zones": zone + 1, "events": events, "clutches": clutches, "powerups": powerups, "goals": goals_done,
	}
