extends RefCounted
## Adventure mode data (owner: adventure agent): 6 worlds x 10 handcrafted levels (level 10 = boss), star
## objectives, rewards, unlock rules and the persistent progress in Save.section("adventure").
## Load by path: const AdventureData := preload("res://scripts/adventure/adventure_data.gd") (no class_name).
##
## Level dictionary (level(id)):
##   id "w1_3", world 1..6, index 1..10, name, theme, variant 0..3 (dawn/day/dusk/night), weather,
##   seed, duration (s, nominal), finish (px of scroll to the finish line), diff [start, end] (difficulty 0..14,
##   interpolated over the course), intro / outro (pattern ids played first / right before the finish),
##   pool {pattern id: weight}, events [[progress 0..1, event id]], checkpoint (bool),
##   objectives [{"type", "target", "text"}] (star 1 finish/defeat, star 2 droplets, star 3 challenge),
##   reward {"coins", ...}, boss (bool), boss_id (world id when boss), mechanic (short text).
## Progress (Save.section("adventure")): stars {id: int}, masks {id: int bitmask of earned stars},
##   best {id: int score}, cleared {id: true}, last (id), seen_unlocks {world: true}.

const WORLD_COUNT := 6
const LEVELS_PER_WORLD := 10
const STARS_PER_WORLD_GATE := 18          ## world N+1 opens with >= 18*N stars (or the world-N boss beaten)
const BOSS_HP := 12                        ## 3 phases x 4
const SCROLL_REF_Y := 0.7                  ## blob reference height (fraction of the view) for finish distances

## Worlds: id, name, theme, mechanic, colour (map / UI accent), boss name, boss tagline, music for the boss.
const WORLDS := [
	{"world": 1, "name": "Candy Hills", "theme": "candy", "color": Color("ff6fa8"), "color2": Color("ffd23f"),
		"mechanic": "Jelly walls: hold SQUEEZE, release to DASH through them",
		"boss": "King Gummy", "boss_tag": "The wobbly tyrant of the hills"},
	{"world": 2, "name": "Ocean Deep", "theme": "ocean", "color": Color("3fd8d0"), "color2": Color("5ab8ff"),
		"mechanic": "Currents push you sideways - rest in bubbles, squeeze the reefs",
		"boss": "Kraken Queen", "boss_tag": "Eight arms, zero manners"},
	{"world": 3, "name": "Jungle Ruins", "theme": "jungle", "color": Color("6fcf4a"), "color2": Color("ffb03a"),
		"mechanic": "Bounce pads and snapping chompers - time your hops",
		"boss": "Chompzilla", "boss_tag": "The hungriest plant in the ruins"},
	{"world": 4, "name": "Neon City", "theme": "neon", "color": Color("b06bff"), "color2": Color("22e4ff"),
		"mechanic": "Lasers and ring gates move to the beat - ride the rhythm",
		"boss": "DJ Prism", "boss_tag": "Drops beats. And lasers."},
	{"world": 5, "name": "Lava Core", "theme": "lava", "color": Color("ff7a1a"), "color2": Color("ffd23f"),
		"mechanic": "Falling rocks and the rising Goo Monster - keep climbing",
		"boss": "Magma Golem", "boss_tag": "Hot-headed and rock-hard"},
	{"world": 6, "name": "Galaxy Rift", "theme": "galaxy", "color": Color("8e6bff"), "color2": Color("ff9bf2"),
		"mechanic": "Magnets pull you in - and every trick you learned, mixed",
		"boss": "Void Eye", "boss_tag": "It sees every wobble"},
]

const WEATHER_IDS := ["", "rain", "snow", "embers", "bubbles", "leaves", "fireflies", "fog", "stardust"]

## Objective types for the 3rd star: no_hit, near_miss, perfect, combo, smash, rare, squeeze, time (boss).
const CHALLENGE_TEXT := {
	"no_hit": "Finish without getting hit",
	"near_miss": "Pull off %d near misses",
	"perfect": "Land %d perfect squeezes",
	"combo": "Reach a %d combo",
	"smash": "Smash %d jelly walls",
	"rare": "Grab %d golden droplets",
	"squeeze": "Squeeze through %d gaps",
	"time": "Win in under %d s",
	"no_hit_boss": "Beat the boss without a hit",
}
## Pattern kinds a challenge needs somewhere in the course (data validation).
const CHALLENGE_KINDS := {
	"smash": ["jelly_wall"],
	"perfect": ["squeeze_gate", "tunnel"],
	"squeeze": ["squeeze_gate", "tunnel", "pulse_gap"],
}

## Per world: 9 course rows + 1 boss row.
## Course row: [name, variant, weather, [challenge, target], intro, pool, outro, events, droplet_target]
## Boss row:   [name, variant, weather, [challenge, target], intro (approach), droplet_target]
const _W := [
	# ------------------------------------------------------------------ 1 Candy Hills: jelly walls & dash
	[
		["Sweet Start", 1, "", ["combo", 10], ["drops_snake", "block_garden", "wall_gap"],
			{"drops_snake": 1.0, "block_garden": 1.2, "wall_gap": 1.2, "kick_pads": 0.6, "breather_heart": 0.4}, [], [], 0],
		["Wobble Walls", 1, "", ["smash", 2], ["drops_snake", "jelly_choice"],
			{"wall_gap": 1.0, "block_garden": 0.8, "jelly_choice": 1.5, "double_wall": 0.8, "breather_wave": 0.4}, [], [], 0],
		["Gumdrop Gates", 0, "", ["no_hit", 0], ["wall_gap", "spike_ledges"],
			{"double_wall": 1.0, "jelly_choice": 1.1, "twin_lanes": 0.8, "mover_lanes": 0.9, "spike_ledges": 0.9, "kick_pads": 0.5}, [], [], 0],
		["Jelly Stack", 0, "", ["smash", 4], ["jelly_stack"],
			{"jelly_stack": 1.3, "jelly_choice": 1.0, "spike_ledges": 0.8, "mover_lanes": 0.8, "bounce_chain": 0.6, "breather_spiral": 0.3}, [], [], 0],
		["Sugar Rush", 2, "", ["near_miss", 4], ["drops_snake"],
			{"jelly_stack": 1.0, "double_wall": 0.8, "spike_ledges": 1.0, "blade_rail": 1.1, "twin_lanes": 0.6, "breather_heart": 0.35}, [], [], 0],
		["Taffy Twist", 2, "snow", ["combo", 20], [],
			{"mover_lanes": 1.0, "jelly_choice": 1.0, "blade_rail": 1.0, "spinner": 1.1, "kick_pads": 0.6, "breather_wave": 0.35}, [], [], 0],
		["Bounce House", 1, "", ["no_hit", 0], ["kick_pads"],
			{"bounce_chain": 1.2, "kick_pads": 0.8, "jelly_stack": 1.0, "spinner": 0.9, "spike_ledges": 0.8, "breather_spiral": 0.35}, [], [], 0],
		["Jelly Factory", 3, "", ["smash", 6], [],
			{"jelly_stack": 1.2, "jelly_choice": 1.0, "goo_field": 0.9, "blade_rail": 0.9, "spinner": 0.8, "breather_heart": 0.35}, ["jelly_factory"], [], 0],
		["Candy Crush", 3, "snow", ["near_miss", 7], [],
			{"jelly_factory": 0.45, "jelly_stack": 1.0, "saw_spiral": 1.0, "crusher": 1.0, "spike_ledges": 0.8, "double_wall": 0.7, "breather_wave": 0.35}, [], [], 0],
		["King Gummy", 2, "", ["time", 75], ["drops_snake", "jelly_choice"], 0],
	],
	# ------------------------------------------------------------------ 2 Ocean Deep: currents, bubbles, squeezes
	[
		["Shallow Reef", 1, "bubbles", ["combo", 12], ["drops_snake", "fan_drift"],
			{"fan_drift": 1.3, "bubble_rest": 0.8, "wall_gap": 1.0, "block_garden": 0.7, "breather_wave": 0.4}, [], [], 0],
		["Bubble Lane", 1, "bubbles", ["no_hit", 0], ["bubble_rest"],
			{"bubble_rest": 0.9, "fan_drift": 1.2, "double_wall": 1.0, "kick_pads": 0.7, "twin_lanes": 0.8}, [], [], 0],
		["Kelp Tunnel", 0, "bubbles", ["near_miss", 4], ["tunnel"],
			{"tunnel": 1.2, "fan_drift": 1.0, "mover_lanes": 0.9, "spike_ledges": 1.0, "breather_heart": 0.35}, [], [], 0],
		["Squeeze Reef", 0, "bubbles", ["perfect", 1], ["squeeze_gate"],
			{"squeeze_gate": 1.3, "tunnel": 1.0, "fan_drift": 1.0, "bubble_rest": 0.6, "blade_rail": 0.8}, [], [], 0],
		["Current Run", 2, "bubbles", ["near_miss", 6], ["fan_drift"],
			{"fan_drift": 1.2, "magnet_bubble": 1.0, "squeeze_gate": 0.8, "spinner": 1.0, "goo_field": 0.7, "breather_spiral": 0.35}, [], [], 0],
		["Pressure Drop", 2, "fog", ["squeeze", 3], ["pulse_gate"],
			{"pulse_gate": 1.1, "fan_drift": 1.0, "squeeze_kick": 1.0, "tunnel": 1.0, "magnet_bubble": 0.8}, [], [], 0],
		["Whirlpool", 3, "bubbles", ["no_hit", 0], [],
			{"spinner": 1.1, "fan_drift": 1.0, "saw_spiral": 1.0, "bubble_rest": 0.7, "pulse_gate": 0.9, "breather_wave": 0.35}, [], [], 0],
		["Riptide", 3, "bubbles", ["perfect", 2], [],
			{"fan_spikes": 0.7, "fan_drift": 1.0, "tunnel_squeeze": 0.6, "squeeze_gate": 1.1, "magnet_bubble": 0.9, "breather_heart": 0.35}, [], [], 0],
		["Abyss", 3, "fog", ["near_miss", 9], [],
			{"fan_spikes": 0.8, "tunnel_squeeze": 0.6, "spinner_pair": 0.6, "pulse_squeeze": 0.6, "fan_drift": 1.0, "magnet_bubble": 0.8, "breather_spiral": 0.35}, ["storm_front"], [], 0],
		["Kraken Queen", 3, "bubbles", ["time", 80], ["drops_snake", "fan_drift"], 0],
	],
	# ------------------------------------------------------------------ 3 Jungle Ruins: bouncers & chompers
	[
		["Vine Hop", 1, "leaves", ["combo", 15], ["kick_pads", "chomper_alley"],
			{"kick_pads": 1.0, "chomper_alley": 1.3, "block_garden": 0.8, "wall_gap": 1.0, "breather_heart": 0.4}, [], [], 0],
		["Snap Trap", 1, "leaves", ["near_miss", 5], ["chomper_alley"],
			{"chomper_alley": 1.4, "bounce_chain": 0.9, "spike_ledges": 1.0, "double_wall": 0.8, "breather_wave": 0.35}, [], [], 0],
		["Ruin Run", 0, "", ["no_hit", 0], ["goo_field"],
			{"goo_field": 1.0, "chomper_alley": 1.1, "crusher": 1.0, "kick_pads": 0.7, "mover_lanes": 0.9}, [], [], 0],
		["Spring Temple", 0, "leaves", ["combo", 18], ["bounce_chain"],
			{"bounce_chain": 1.2, "squeeze_kick": 1.0, "chomper_alley": 1.1, "blade_rail": 0.9, "breather_spiral": 0.4}, [], [], 0],
		["Totem Trail", 2, "rain", ["near_miss", 7], [],
			{"crusher": 1.0, "chomper_alley": 1.2, "saw_spiral": 0.9, "goo_field": 0.8, "spike_corridor": 0.9, "breather_heart": 0.35}, [], [], 0],
		["Chomp Canyon", 2, "leaves", ["no_hit", 0], [],
			{"chomper_alley": 1.2, "spike_corridor": 1.0, "bounce_chain": 0.8, "choice_lanes": 1.0, "breather_wave": 0.35}, ["chomp_canyon"], [], 0],
		["Mossy Gears", 3, "fireflies", ["combo", 25], [],
			{"crusher_tunnel": 0.6, "chomper_alley": 1.0, "goo_field": 0.9, "sliding_gap": 0.6, "kick_pads": 0.7, "breather_spiral": 0.35}, [], [], 0],
		["Overgrowth", 3, "rain", ["near_miss", 9], [],
			{"chomp_canyon": 0.5, "blade_gauntlet": 0.5, "chomper_alley": 1.0, "bounce_chain": 0.8, "choice_lanes": 1.0, "breather_heart": 0.35}, [], [], 0],
		["Lost Idol", 3, "fireflies", ["no_hit", 0], [],
			{"chomp_canyon": 0.5, "crusher_double": 0.6, "spike_corridor": 0.9, "chomper_alley": 1.0, "squeeze_kick": 0.8, "breather_wave": 0.35}, [], [], 0],
		["Chompzilla", 2, "leaves", ["time", 85], ["kick_pads", "chomper_alley"], 0],
	],
	# ------------------------------------------------------------------ 4 Neon City: lasers, rings, rhythm
	[
		["Night Drive", 3, "rain", ["near_miss", 5], ["laser_lanes"],
			{"laser_lanes": 1.2, "wall_gap": 0.9, "mover_lanes": 0.9, "pulse_gate": 1.0, "breather_wave": 0.4}, [], [], 0],
		["Ring Road", 3, "", ["no_hit", 0], ["ring_gate"],
			{"ring_gate": 1.4, "laser_lanes": 1.0, "pulse_gate": 0.9, "double_wall": 0.8, "breather_heart": 0.35}, [], [], 0],
		["Beat Street", 2, "rain", ["combo", 20], ["gate_beat"],
			{"gate_beat": 1.2, "ring_gate": 1.0, "laser_lanes": 1.0, "spinner": 0.9, "breather_spiral": 0.35}, [], [], 0],
		["Sweep Zone", 2, "fog", ["perfect", 2], ["laser_sweep"],
			{"laser_sweep": 1.1, "ring_gate": 1.0, "gate_beat": 0.9, "squeeze_gate": 1.1, "breather_wave": 0.35}, [], [], 0],
		["Bass Drop", 3, "rain", ["near_miss", 9], ["laser_beat"],
			{"laser_beat": 1.2, "ring_rhythm": 1.0, "gate_beat": 0.9, "laser_sweep": 0.9, "breather_heart": 0.35}, [], [], 0],
		["Rhythm Ride", 3, "", ["no_hit", 0], ["ring_rhythm"],
			{"ring_rhythm": 1.1, "laser_beat": 1.0, "pulse_squeeze": 0.6, "sliding_gap": 0.6, "breather_spiral": 0.35}, [], [], 0],
		["Glitch Alley", 2, "fog", ["combo", 30], [],
			{"laser_blades": 0.6, "ring_rhythm": 1.0, "laser_sweep": 1.0, "magnet_bubble": 0.8, "spinner_pair": 0.5, "breather_wave": 0.35}, [], [], 0],
		["Disco Inferno", 3, "rain", ["near_miss", 11], [],
			{"laser_beat": 1.0, "ring_rhythm": 1.0, "laser_blades": 0.6, "gate_beat": 0.9, "breather_heart": 0.35}, ["laser_disco"], [], 0],
		["Neon Overdrive", 3, "fog", ["no_hit", 0], [],
			{"laser_disco": 0.45, "spinner_gauntlet": 0.4, "ring_rhythm": 1.0, "laser_blades": 0.7, "crusher_double": 0.5, "breather_spiral": 0.35}, [], [], 0],
		["DJ Prism", 3, "rain", ["time", 90], ["laser_lanes", "ring_gate"], 0],
	],
	# ------------------------------------------------------------------ 5 Lava Core: rain & the rising goo
	[
		["Hot Steps", 2, "embers", ["near_miss", 5], ["rain_lanes"],
			{"rain_lanes": 1.2, "wall_gap": 0.9, "spike_ledges": 1.0, "blade_rail": 0.9, "breather_heart": 0.4}, [], [], 0],
		["Ember Falls", 2, "embers", ["no_hit", 0], ["drops_snake"],
			{"rain_lanes": 1.2, "crusher": 1.0, "saw_spiral": 0.9, "double_wall": 0.8, "breather_wave": 0.35}, [], [[0.45, "chaser"]], 0],
		["Magma Rise", 3, "embers", ["rare", 4], [],
			{"rain_lanes": 1.1, "crusher": 1.0, "spike_corridor": 0.9, "blade_rail": 0.9, "breather_spiral": 0.35}, [], [[0.3, "chaser"], [0.7, "chaser"]], 0],
		["Crusher Works", 1, "fog", ["near_miss", 9], ["crusher"],
			{"crusher_double": 0.7, "crusher_tunnel": 0.6, "rain_lanes": 1.0, "saw_spiral": 1.0, "crusher": 0.8, "breather_heart": 0.35}, [], [], 0],
		["Ash Storm", 2, "embers", ["no_hit", 0], [],
			{"storm_front": 0.5, "rain_lanes": 1.0, "fan_drift": 0.9, "crusher": 1.0, "breather_wave": 0.35}, ["storm_front"], [[0.6, "chaser"]], 0],
		["Lava Tubes", 3, "embers", ["perfect", 2], ["tunnel"],
			{"tunnel_squeeze": 0.6, "crusher_tunnel": 0.6, "rain_lanes": 1.0, "squeeze_gate": 1.0, "blade_gauntlet": 0.5, "breather_spiral": 0.35}, [], [], 0],
		["Molten Run", 3, "embers", ["combo", 30], [],
			{"rain_lanes": 1.0, "storm_front": 0.5, "sliding_gap": 0.6, "blade_gauntlet": 0.5, "saw_spiral": 0.9, "breather_heart": 0.35}, [], [[0.25, "chaser"], [0.65, "chaser"]], 0],
		["Furnace", 3, "fog", ["near_miss", 12], [],
			{"storm_front": 0.5, "crusher_double": 0.6, "saw_spiral": 0.9, "blade_gauntlet": 0.5, "chomp_canyon": 0.4, "breather_wave": 0.35}, [], [], 0],
		["Core Breach", 3, "embers", ["no_hit", 0], [],
			{"storm_front": 0.5, "crusher_double": 0.6, "laser_blades": 0.5, "spinner_gauntlet": 0.4, "rain_lanes": 1.0, "breather_spiral": 0.35}, [], [[0.5, "chaser"]], 0],
		["Magma Golem", 3, "embers", ["time", 95], ["rain_lanes", "crusher"], 0],
	],
	# ------------------------------------------------------------------ 6 Galaxy Rift: magnets + everything
	[
		["Starfall", 3, "stardust", ["near_miss", 7], ["magnet_bubble"],
			{"magnet_bubble": 1.2, "bubble_rest": 0.7, "drops_snake": 0.6, "wall_gap": 0.8, "spinner": 1.0, "breather_heart": 0.35}, [], [], 0],
		["Gravity Well", 3, "stardust", ["no_hit", 0], ["bubble_magnets"],
			{"magnet_bubble": 1.0, "bubble_magnets": 1.0, "spinner": 1.0, "ring_gate": 1.0, "breather_wave": 0.35}, [], [], 0],
		["Comet Trail", 2, "stardust", ["combo", 25], ["rain_lanes"],
			{"magnet_river": 0.6, "rain_lanes": 1.0, "laser_lanes": 1.0, "magnet_bubble": 0.9, "breather_spiral": 0.35}, [], [], 0],
		["Orbit", 3, "stardust", ["near_miss", 11], ["spinner_pair"],
			{"spinner_pair": 0.6, "ring_rhythm": 1.0, "bubble_magnets": 0.9, "magnet_river": 0.6, "spinner": 0.9, "breather_heart": 0.35}, [], [], 0],
		["Nebula", 2, "fog", ["smash", 3], ["jelly_stack"],
			{"magnet_river": 0.6, "laser_beat": 1.0, "jelly_stack": 1.0, "fan_drift": 0.9, "chomper_alley": 1.0, "breather_wave": 0.35}, [], [], 0],
		["Event Horizon", 3, "stardust", ["no_hit", 0], [],
			{"doom_spiral": 0.4, "magnet_river": 0.6, "ring_rhythm": 1.0, "crusher_double": 0.5, "bubble_magnets": 0.8, "breather_spiral": 0.35}, [], [], 0],
		["Quasar", 3, "stardust", ["combo", 35], [],
			{"laser_disco": 0.4, "chomp_canyon": 0.4, "magnet_river": 0.6, "spinner_gauntlet": 0.4, "storm_front": 0.4, "laser_beat": 0.9, "breather_heart": 0.35}, [], [[0.5, "chaser"]], 0],
		["Warp Gate", 2, "fog", ["perfect", 2], ["squeeze_gate"],
			{"doom_spiral": 0.4, "jelly_factory": 0.4, "laser_blades": 0.6, "magnet_river": 0.6, "pulse_squeeze": 0.6, "squeeze_gate": 0.9, "breather_wave": 0.35}, [], [], 0],
		["Rift Core", 3, "stardust", ["no_hit", 0], [],
			{"doom_spiral": 0.45, "laser_disco": 0.45, "chomp_canyon": 0.45, "storm_front": 0.45, "jelly_factory": 0.45, "spinner_gauntlet": 0.4, "breather_spiral": 0.35}, [], [], 0],
		["Void Eye", 3, "stardust", ["time", 100], ["magnet_bubble", "spinner"], 0],
	],
]

## Difficulty ramp per world: [first level start, last course level end] (boss uses the world's top).
const _DIFF := [[0.0, 4.5], [2.0, 7.0], [3.0, 8.5], [4.0, 10.0], [6.0, 12.0], [7.0, 13.5]]

## Star-2 droplet targets: ~45% of the droplets each level's course spawns for its seed, rounded to 5
## (calibrated with tests/test_adventure.gd, which prints the counts and asserts every target <= 75%).
const DROPLET_TARGETS := [
	[90, 90, 100, 130, 130, 100, 160, 160, 200, 95],
	[110, 115, 120, 110, 150, 145, 185, 185, 205, 110],
	[135, 155, 140, 170, 220, 200, 220, 235, 250, 130],
	[110, 140, 165, 210, 240, 220, 275, 255, 270, 135],
	[150, 195, 180, 225, 185, 220, 270, 330, 280, 140],
	[190, 215, 225, 225, 310, 280, 320, 280, 350, 170],
]

static var _levels: Dictionary = {}
static var _order: Array = []


# =========================================================================================== data access

static func _ensure() -> void:
	if not _levels.is_empty():
		return
	for wi in WORLD_COUNT:
		var rows: Array = _W[wi]
		for li in LEVELS_PER_WORLD:
			var lv := _build_level(wi + 1, li + 1, rows[li])
			_levels[lv.id] = lv
			_order.append(lv.id)


static func _build_level(w: int, idx: int, row: Array) -> Dictionary:
	var wd: Dictionary = WORLDS[w - 1]
	var boss := idx == LEVELS_PER_WORLD
	var id := "w%d_%d" % [w, idx]
	var dr: Array = _DIFF[w - 1]
	var f0 := float(idx - 1) / 9.0
	var f1 := float(idx) / 9.0
	var d0 := lerpf(float(dr[0]), float(dr[1]), f0 * 0.8)
	var d1 := lerpf(float(dr[0]), float(dr[1]), minf(f1, 1.0))
	if boss:
		d0 = float(dr[1]) - 1.0
		d1 = float(dr[1])
	var ch: Array = row[3]
	var duration := minf(62.0 + 5.0 * float(idx - 1) + 6.0 * float(w - 1), 140.0)
	var lv := {
		"id": id, "world": w, "index": idx, "name": str(row[0]), "theme": str(wd.theme),
		"variant": int(row[1]), "weather": str(row[2]), "boss": boss,
		"seed": 7919 * w + 104729 * idx + 31337,
		"diff": [snappedf(d0, 0.1), snappedf(d1, 0.1)],
		"mechanic": str(wd.mechanic), "world_name": str(wd.name), "color": wd.color,
		"intro": (row[4] as Array).duplicate(),
		"checkpoint": idx >= 5,
	}
	var drops := int((DROPLET_TARGETS[w - 1] as Array)[idx - 1])
	if boss:
		lv["boss_id"] = "w%d" % w
		lv["boss_name"] = str(wd.boss)
		lv["boss_tag"] = str(wd.boss_tag)
		lv["pool"] = {}
		lv["outro"] = []
		lv["events"] = []
		lv["duration"] = 90.0
		# approach stretch before the arena (px of scroll); the level ends when the boss is beaten
		lv["arena_at"] = 2600.0 + 300.0 * float(w - 1)
		lv["finish"] = 0.0
	else:
		lv["pool"] = (row[5] as Dictionary).duplicate()
		lv["outro"] = (row[6] as Array).duplicate()
		lv["events"] = (row[7] as Array).duplicate(true)
		lv["duration"] = duration
		lv["finish"] = snappedf(duration * speed_at((d0 + d1) * 0.5), 10.0)
	var ctype := str(ch[0])
	var ctarget := int(ch[1])
	if boss and ctype == "no_hit":
		ctype = "no_hit_boss"
	lv["objectives"] = [
		{"type": "finish", "target": 1, "text": ("Defeat %s" % str(wd.boss)) if boss else "Reach the finish line"},
		{"type": "droplets", "target": drops, "text": "Collect %d droplets" % drops},
		{"type": ctype, "target": ctarget, "text": challenge_text(ctype, ctarget)},
	]
	var coins := 15 + 5 * idx + 10 * (w - 1)
	lv["reward"] = {"coins": coins, "xp": 40 + 10 * w}
	if boss:
		lv["reward"] = {"coins": 150 + 50 * (w - 1), "xp": 200 + 50 * w, "tokens": 1,
			"chest": "epic" if w >= 4 else "rare", "pass_xp": 150}
	return lv


static func challenge_text(ctype: String, target: int) -> String:
	var t := str(CHALLENGE_TEXT.get(ctype, ctype.capitalize()))
	return t % target if t.contains("%d") else t


## Scroll speed (px/s) at a difficulty value -- mirrors the game's formula.
static func speed_at(d: float) -> float:
	return minf(Tuning.SCROLL_BASE + Tuning.SCROLL_PER_LEVEL * d, Tuning.SCROLL_MAX)


static func level(id: String) -> Dictionary:
	_ensure()
	return _levels.get(id, {})


static func has_level(id: String) -> bool:
	_ensure()
	return _levels.has(id)


static func all_level_ids() -> Array:
	_ensure()
	return _order.duplicate()


static func level_id(w: int, idx: int) -> String:
	return "w%d_%d" % [w, idx]


static func world(w: int) -> Dictionary:
	return WORLDS[clampi(w, 1, WORLD_COUNT) - 1]


static func world_of(id: String) -> int:
	var lv := level(id)
	return int(lv.get("world", 1))


static func levels_of(w: int) -> Array:
	var out: Array = []
	for i in LEVELS_PER_WORLD:
		out.append(level(level_id(w, i + 1)))
	return out


## Next level id in play order ("" after the last boss).
static func next_level_id(id: String) -> String:
	_ensure()
	var i := _order.find(id)
	if i < 0 or i + 1 >= _order.size():
		return ""
	return _order[i + 1]


## Short label "1-3" (boss: "1-B").
static func short_label(id: String) -> String:
	var lv := level(id)
	if lv.is_empty():
		return id
	return "%d-%s" % [int(lv.world), "B" if bool(lv.boss) else str(int(lv.index))]


## Course spec for LevelGenerator.set_course().
static func course_spec(id: String) -> Dictionary:
	var lv := level(id)
	if lv.is_empty():
		return {}
	var spec := {
		"id": id, "intro": (lv.intro as Array).duplicate(), "outro": (lv.outro as Array).duplicate(),
		"pool": (lv.pool as Dictionary).duplicate(), "finish": float(lv.finish), "checkpoint": bool(lv.checkpoint),
	}
	if bool(lv.boss):
		spec["boss"] = str(lv.boss_id)
		spec["boss_hp"] = BOSS_HP
		spec["arena_at"] = float(lv.arena_at)
		spec["finish"] = 0.0
		spec["checkpoint"] = false
	return spec


# =========================================================================================== progress

static func progress() -> Dictionary:
	var s: Dictionary = Save.section("adventure")
	for k in ["stars", "masks", "best", "cleared", "seen_unlocks"]:
		if not (s.get(k) is Dictionary):
			s[k] = {}
	return s


static func stars_of(id: String) -> int:
	return int((progress().stars as Dictionary).get(id, 0))


static func mask_of(id: String) -> int:
	return int((progress().masks as Dictionary).get(id, 0))


static func best_of(id: String) -> int:
	return int((progress().best as Dictionary).get(id, 0))


static func is_cleared(id: String) -> bool:
	return bool((progress().cleared as Dictionary).get(id, false))


## Total stars over every level (public helper for other modules: menu ADVENTURE button, pass, achievements).
static func total_stars() -> int:
	var n := 0
	for v in (progress().stars as Dictionary).values():
		n += int(v)
	return n


static func world_stars(w: int) -> int:
	var n := 0
	for i in LEVELS_PER_WORLD:
		n += stars_of(level_id(w, i + 1))
	return n


static func max_stars() -> int:
	return WORLD_COUNT * LEVELS_PER_WORLD * 3


static func boss_cleared(w: int) -> bool:
	return is_cleared(level_id(w, LEVELS_PER_WORLD))


## Stars needed to open world w through the star gate (0 for world 1).
static func gate_stars(w: int) -> int:
	return STARS_PER_WORLD_GATE * (w - 1)


## World w is open: world 1 always; world N+1 with >= 18*N stars or the world-N boss beaten.
static func is_world_unlocked(w: int) -> bool:
	if w <= 1:
		return true
	if w > WORLD_COUNT:
		return false
	return total_stars() >= gate_stars(w) or boss_cleared(w - 1)


## A level is playable when its world is open and the previous level of that world is cleared.
static func is_level_unlocked(id: String) -> bool:
	var lv := level(id)
	if lv.is_empty():
		return false
	if not is_world_unlocked(int(lv.world)):
		return false
	if int(lv.index) == 1:
		return true
	return is_cleared(level_id(int(lv.world), int(lv.index) - 1))


## The level the map should focus: the first unlocked, uncleared level (else the last played / last level).
static func current_level_id() -> String:
	_ensure()
	for id in _order:
		if is_level_unlocked(id) and not is_cleared(id):
			return id
	var last := str(progress().get("last", ""))
	if has_level(last):
		return last
	return _order[_order.size() - 1]


static func highest_unlocked_world() -> int:
	var w := 1
	for i in range(2, WORLD_COUNT + 1):
		if is_world_unlocked(i):
			w = i
	return w


## Which star objectives a finished/failed run met: bitmask (1 = finish, 2 = droplets, 4 = challenge).
## Stars only count when the level was finished. stats: {"finished", "droplets", "hits", "near_misses",
## "perfects", "best_combo", "smashes", "rares", "squeezes", "time"(boss fight seconds)}.
static func evaluate(id: String, stats: Dictionary) -> int:
	var lv := level(id)
	if lv.is_empty() or not bool(stats.get("finished", false)):
		return 0
	var mask := 1
	var objs: Array = lv.objectives
	if int(stats.get("droplets", 0)) >= int(objs[1].target):
		mask |= 2
	if objective_met(objs[2], stats):
		mask |= 4
	return mask


static func objective_met(o: Dictionary, stats: Dictionary) -> bool:
	var fin := bool(stats.get("finished", false))
	match str(o.type):
		"finish":
			return fin
		"no_hit", "no_hit_boss":
			return fin and int(stats.get("hits", 0)) == 0
		"time":
			return fin and float(stats.get("time", 1e9)) <= float(o.target)
	return objective_value(o, stats) >= int(o.get("target", 1))


## Live value of an objective (for HUD chips). For "no_hit": hits so far; "time": seconds so far.
static func objective_value(o: Dictionary, stats: Dictionary) -> int:
	match str(o.type):
		"finish":
			return 1 if bool(stats.get("finished", false)) else 0
		"droplets":
			return int(stats.get("droplets", 0))
		"near_miss":
			return int(stats.get("near_misses", 0))
		"perfect":
			return int(stats.get("perfects", 0))
		"combo":
			return int(stats.get("best_combo", 0))
		"smash":
			return int(stats.get("smashes", 0))
		"rare":
			return int(stats.get("rares", 0))
		"squeeze":
			return int(stats.get("squeezes", 0))
		"no_hit", "no_hit_boss":
			return int(stats.get("hits", 0))
		"time":
			return int(stats.get("time", 0.0))
	return 0


static func popcount(mask: int) -> int:
	var n := 0
	for i in 3:
		if mask & (1 << i):
			n += 1
	return n


## Store a run's outcome. Returns {"stars": int (this run), "mask": int, "best_stars": int, "new_stars": int,
## "first_clear": bool, "new_best": bool, "reward": Dictionary (granted now, maybe empty), "boss": bool,
## "world_complete": bool, "unlocked_world": int (0 = none newly opened), "next_id": String,
## "next_unlocked": bool}.
static func record_result(id: String, mask: int, score: int) -> Dictionary:
	var lv := level(id)
	var p := progress()
	var w := int(lv.get("world", 1))
	var worlds_before: Array = []
	for i in range(1, WORLD_COUNT + 1):
		worlds_before.append(is_world_unlocked(i))
	var old_mask := mask_of(id)
	var new_mask := old_mask | mask
	var old_stars := popcount(old_mask)
	var stars_now := popcount(new_mask)
	var first_clear := (mask & 1) != 0 and not is_cleared(id)
	(p.masks as Dictionary)[id] = new_mask
	(p.stars as Dictionary)[id] = stars_now
	var new_best := score > best_of(id) and (mask & 1) != 0
	if new_best:
		(p.best as Dictionary)[id] = score
	if (mask & 1) != 0:
		(p.cleared as Dictionary)[id] = true
	p["last"] = id
	var reward := {}
	if first_clear:
		reward = (lv.reward as Dictionary).duplicate()
	var extra := (stars_now - old_stars) * 5
	if stars_now == 3 and old_stars < 3:
		extra += 20
	if extra > 0:
		reward["coins"] = int(reward.get("coins", 0)) + extra
	var unlocked := 0
	for i in range(1, WORLD_COUNT + 1):
		if not bool(worlds_before[i - 1]) and is_world_unlocked(i):
			unlocked = i
	Save.mark_dirty()
	var nxt := next_level_id(id)
	return {"stars": popcount(mask), "mask": mask, "best_stars": stars_now, "new_stars": stars_now - old_stars,
		"new_mask": new_mask & ~old_mask, "first_clear": first_clear, "new_best": new_best, "reward": reward,
		"boss": bool(lv.get("boss", false)), "world_complete": first_clear and bool(lv.get("boss", false)),
		"unlocked_world": unlocked, "next_id": nxt, "next_unlocked": nxt != "" and is_level_unlocked(nxt),
		"world": w}


## Grant a reward dict through Progress.grant_reward (meta agent) when available, else coins only.
static func grant(reward: Dictionary) -> Dictionary:
	if reward.is_empty():
		return {}
	var pr: Node = _autoload("Progress")
	if pr != null and pr.has_method("grant_reward"):
		var res: Variant = pr.call("grant_reward", reward)
		return res if res is Dictionary else {}
	var c := int(reward.get("coins", 0))
	if c > 0:
		Save.add_coins(c)
	return {"coins": c}


static func _autoload(n: String) -> Node:
	var ml := Engine.get_main_loop() as SceneTree
	return ml.root.get_node_or_null(n) if ml != null else null


## Testing / debugging: wipe adventure progress.
static func reset_progress() -> void:
	var p := progress()
	for k in ["stars", "masks", "best", "cleared", "seen_unlocks"]:
		p[k] = {}
	p.erase("last")
	Save.mark_dirty()
