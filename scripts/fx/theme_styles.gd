class_name ThemeStyles
extends RefCounted
## Visual definition of each world theme. All keys below exist for every theme.
## Theme ids (fixed): candy, bubble, neon, ocean, galaxy, jungle, crystal, sunset, aurora, lava
##
## Keys (all themes):
##   id, name, dark (bool: night/glowing theme -> additive glows, light text)
##   bg_mode (int 0..9, background shader mode), bg_top, bg_bottom, bg_accent, bg_accent2
##   solid, solid_light, solid_dark          soft blocks / walls
##   hazard, hazard_glow, warning           spiky / glowing danger + telegraph colour
##   droplet_colors (Array[Color]), rare_color
##   text, text_outline                     HUD text over the background
##   ambient (ambient particle kind), ambient_colors (Array[Color])
##   vignette (Color, overlay edge tint), obstacle_style (= id), obstacle_weights {kind: mult}, music (= id)

const IDS := ["candy", "bubble", "neon", "ocean", "galaxy", "jungle", "crystal", "sunset", "aurora", "lava"]

## Compact table: [name, dark, bg_top, bg_bottom, accent, accent2, solid, solid_light, solid_dark,
##                 hazard, hazard_glow, warning, droplets, text, text_outline, ambient, ambient_colors, vignette]
const _DEF := {
	"candy": ["Candy Land", false, "ffb0d2", "ffdcb6", "fff4fa", "ff86bb", "8fd3ff", "d6f1ff", "4a8fc9",
		"ff3b62", "ffb3c1", "ffd23f", ["2fe0bd", "ffd84a", "b583ff"], "4a2040", "ffffff",
		"sprinkles", ["ffffff", "ff6fa8", "3fd8b4", "ffd23f", "5ab8ff", "a27bff"], "8a2d6a"],
	"bubble": ["Bubble Bath", false, "8fe3f2", "d8ccff", "ffffff", "ffb8ec", "a8c8ff", "e6f0ff", "6f8fd8",
		"ff4f86", "ffb0c8", "ffcf4a", ["ff73cf", "7f6bff", "1fcfae"], "2c3a72", "ffffff",
		"bubbles", ["ffffff", "c9f6ff", "ffd6f5"], "4a4aa0"],
	"neon": ["Neon Drive", true, "07041a", "2a0a4a", "8b4dff", "22e4ff", "29d8ff", "a6f4ff", "1b4f8a",
		"ff2e88", "ff7ab8", "ffe94a", ["39ff88", "ffe94a", "ff8bf0"], "ffffff", "2a0a4a",
		"neon", ["ff3fd1", "22e4ff", "8b4dff"], "12002a"],
	"ocean": ["Deep Blue", true, "1598ad", "071c47", "c8fbff", "3fe0cf", "6fd0c0", "c8f5e8", "2c7a7b",
		"ff6b5a", "ffb199", "ffd166", ["7df9ff", "ffe08a", "b0ff9e"], "ffffff", "06304a",
		"ocean", ["d8fbff", "8ff5ea", "b8ffd9"], "021433"],
	"galaxy": ["Star Galaxy", true, "0a0620", "1d0f47", "a24dff", "3d7bff", "7b5cc9", "c3b0ff", "3d2a73",
		"ff4fa3", "ff9ad1", "ffd75e", ["8ee8ff", "ff9bf2", "fff38a"], "ffffff", "1a0b3d",
		"stars", ["ffffff", "c9d8ff", "ffd6fb", "fff3b0"], "0a0420"],
	"jungle": ["Wild Jungle", false, "a6e07c", "1f5a38", "fff6b0", "2f8a4c", "c08552", "f0c894", "6b4426",
		"ff4f2e", "ffae8a", "ffe14d", ["d4ff5e", "5ef0ff", "ff8ad8"], "1d3a1f", "ffffff",
		"fireflies", ["f4ff8a", "d8ff6a", "fff3a0"], "0f2e16"],
	"crystal": ["Crystal Cave", false, "cbb8ff", "4a2a8c", "ffffff", "8ff0ff", "a9dcff", "eef8ff", "5a6fd6",
		"ff3d7f", "ff9cc0", "ffd84d", ["9ff7ff", "ffb3f5", "fff07a"], "3a1f6e", "ffffff",
		"sparkles", ["ffffff", "b9f6ff", "ffc9f7"], "2a1260"],
	"sunset": ["Sunset Beach", false, "ffa35e", "6a2c7a", "ffe27a", "ff5f8f", "6b3f9e", "a888e0", "36205e",
		"ff1f4f", "ffd0a0", "fff26a", ["ffe08a", "5ef2ff", "ff9ee0"], "4a1a3a", "ffffff",
		"dust", ["fff0b8", "ffd08a", "ffb3c8"], "5a1640"],
	"aurora": ["Northern Lights", true, "040b22", "143e5c", "5effb1", "b48cff", "8fd8ff", "e6faff", "3a6fa8",
		"ff4f7b", "ff9ab4", "fff07a", ["7dffc4", "ffe57a", "d6a6ff"], "ffffff", "0a1a3a",
		"snow", ["ffffff", "e0f4ff", "c8ffe8"], "020818"],
	"lava": ["Lava Core", true, "160606", "3c0a06", "e8400e", "ffb02e", "7a5c6c", "bfa2b0", "3a2030",
		"ff7a1a", "ffe07a", "fff2a8", ["ff6bd5", "6bf0ff", "ffe066"], "ffffff", "2a0604",
		"embers", ["ffb02e", "ff6a1a", "ffe07a"], "1a0000"],
}

## Generator bias per theme (obstacle kind -> weight multiplier; missing kinds = 1.0).
const _WEIGHTS := {
	"candy": {"bouncer": 1.4, "mover": 1.25, "spinner": 1.15, "block": 1.1},
	"bubble": {"safe_bubble": 1.7, "bouncer": 1.45, "pulse_gap": 1.3, "magnet": 0.8},
	"neon": {"laser": 1.9, "blade": 1.25, "pulse_gap": 1.2, "bouncer": 0.8},
	"ocean": {"magnet": 1.7, "safe_bubble": 1.6, "mover": 1.2, "crusher": 0.75},
	"galaxy": {"magnet": 1.5, "spinner": 1.4, "blade": 1.15, "laser": 1.1},
	"jungle": {"spike_row": 1.5, "mover": 1.35, "tunnel": 1.2, "bouncer": 1.1},
	"crystal": {"squeeze_gate": 1.45, "spike_row": 1.35, "tunnel": 1.3, "blade": 1.1},
	"sunset": {"bouncer": 1.35, "mover": 1.3, "wall_gap": 1.2, "pulse_gap": 1.15},
	"aurora": {"blade": 1.3, "squeeze_gate": 1.2, "spinner": 1.25, "laser": 1.1},
	"lava": {"crusher": 1.9, "spike_row": 1.35, "blade": 1.2, "safe_bubble": 0.8},
}

static var _cache: Dictionary = {}


static func get_style(theme_id: String) -> Dictionary:
	var id := theme_id if _DEF.has(theme_id) else "candy"
	if not _cache.has(id):
		_cache[id] = _build(id)
	# deep copy: callers may tweak their copy without corrupting the shared definition
	return (_cache[id] as Dictionary).duplicate(true)


static func has_theme(theme_id: String) -> bool:
	return _DEF.has(theme_id)


static func display_name(theme_id: String) -> String:
	return String((_DEF.get(theme_id, _DEF["candy"]) as Array)[0])


static func _build(id: String) -> Dictionary:
	var d: Array = _DEF[id]
	var drops: Array = []
	for h in d[12]:
		drops.append(Color(String(h)))
	var amb: Array = []
	for h in d[16]:
		amb.append(Color(String(h)))
	return {
		"id": id,
		"name": String(d[0]),
		"dark": bool(d[1]),
		"bg_mode": IDS.find(id),
		"bg_top": Color(String(d[2])), "bg_bottom": Color(String(d[3])),
		"bg_accent": Color(String(d[4])), "bg_accent2": Color(String(d[5])),
		"solid": Color(String(d[6])), "solid_light": Color(String(d[7])), "solid_dark": Color(String(d[8])),
		"hazard": Color(String(d[9])), "hazard_glow": Color(String(d[10])), "warning": Color(String(d[11])),
		"droplet_colors": drops,
		"rare_color": Color("ffd700"),
		"text": Color(String(d[13])),
		"text_outline": Color(String(d[14])),
		"ambient": String(d[15]),
		"ambient_colors": amb,
		"vignette": Color(String(d[17])),
		"obstacle_style": id,
		"obstacle_weights": (_WEIGHTS[id] as Dictionary).duplicate(),
		"music": id,
	}
