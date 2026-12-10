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

# =============================================================================================== variants
## Environment variants (GameBackground.set_variant): 0 dawn, 1 day, 2 dusk, 3 night. Each theme has a
## default variant (= the base palette above) and per variant the background palette
## [top, bottom, accent, accent2, land (far landmark silhouette), rim (light colour)].
const VARIANT_NAMES := ["dawn", "day", "dusk", "night"]
const VARIANT_COUNT := 4
const _VAR := {
	"candy": [1, [["e3b6f0", "ffd2bc", "fff6f0", "f58cc0", "d79ccf", "fff2dc"],
		["ffb0d2", "ffdcb6", "fff4fa", "ff86bb", "f294c3", "ffffff"],
		["e889c4", "ffb38a", "ffe8d2", "ff6fa2", "c46aa4", "ffd59a"],
		["3b2c72", "7a4a96", "ffd8f2", "d46fb8", "2a1f5a", "c0aaff"]]],
	"bubble": [1, [["f2a6cc", "c6b2f2", "ffffff", "ffc2e2", "d49ad8", "fff0e0"],
		["8fe3f2", "d8ccff", "ffffff", "ffb8ec", "b2cff5", "ffffff"],
		["b98ae0", "f5a896", "fff0e6", "ff9ccf", "9a6fc6", "ffd2a8"],
		["1e2a6a", "4c3c8e", "dfe8ff", "c58cff", "222c66", "9fd8ff"]]],
	"neon": [3, [["2a0e4e", "6a2470", "b45cff", "ff6ad5", "170830", "ff7ad8"],
		["1c1658", "4a2a8a", "7a6dff", "3ff0ff", "120c38", "7ff4ff"],
		["2a0838", "7a1a52", "ff5fa8", "ffb347", "1a0520", "ffb347"],
		["07041a", "2a0a4a", "8b4dff", "22e4ff", "05031a", "22e4ff"]]],
	"ocean": [1, [["6fa6be", "162a5a", "ffd6c4", "7fe0c0", "1a3a5c", "ffc8b0"],
		["1598ad", "071c47", "c8fbff", "3fe0cf", "0b3a58", "c8fbff"],
		["3e5a92", "140c3c", "ffb88a", "5fb8d0", "1a1a44", "ffa880"],
		["0a3352", "030a24", "9fc8ff", "2fbfd0", "041a30", "7fd8ff"]]],
	"galaxy": [3, [["1a0820", "3a0f3a", "ff5fa8", "ff9f5a", "1e0a1c", "ffb27a"],
		["0c1030", "1a2a5a", "4da8ff", "7d5cff", "101632", "8fd0ff"],
		["081a24", "10304a", "3ff0c8", "4d7bff", "0a1c26", "7fffd8"],
		["0a0620", "1d0f47", "a24dff", "3d7bff", "120a2e", "c49bff"]]],
	"jungle": [1, [["e8e0a0", "2a6044", "fff0c0", "4f9a5c", "7a9a72", "fff2c0"],
		["a6e07c", "1f5a38", "fff6b0", "2f8a4c", "6aa070", "fffbd0"],
		["f0b070", "3a3a2a", "ffd080", "8a7a2c", "8a6a48", "ffc070"],
		["0e2a3a", "0a1a18", "b0ffd0", "1f5a48", "12303a", "8fd8ff"]]],
	"crystal": [1, [["f0c0e8", "6a2a8c", "ffffff", "ffb0e0", "b48ad6", "fff0ff"],
		["cbb8ff", "4a2a8c", "ffffff", "8ff0ff", "9f88e2", "e8fbff"],
		["e0a0c0", "4a1a6a", "ffe0c0", "ffb070", "8a5a9a", "ffd0a0"],
		["1a1a4a", "0a0a2a", "b0f0ff", "4fe0ff", "1c1e52", "6ff0ff"]]],
	"sunset": [2, [["a8c8f0", "8a6aa8", "fff0c0", "ffb0c8", "6a5a8a", "fff0d0"],
		["6ac8f5", "5a4a9a", "fff2a0", "ffb070", "4a3a7a", "ffffff"],
		["ffa35e", "6a2c7a", "ffe27a", "ff5f8f", "4a1d5a", "ffd27a"],
		["0a0f2e", "22184a", "dfe6ff", "5a4aa0", "06081c", "9fb0ff"]]],
	"aurora": [3, [["3a3060", "b08098", "ffb8d0", "b48cff", "2c2a4a", "ffc8d8"],
		["1e3c6e", "4a7898", "a0ffd8", "d0b8ff", "2a4a6a", "e0f4ff"],
		["1a1848", "7a4868", "ff9a8a", "b48cff", "1c1c3c", "ffb090"],
		["040b22", "143e5c", "5effb1", "b48cff", "0c1c34", "aaffe0"]]],
	"lava": [1, [["3a1a0c", "6a2a0a", "ff8a2a", "ffd04a", "220c06", "ffb050"],
		["160606", "3c0a06", "e8400e", "ffb02e", "140504", "ff8a3a"],
		["200414", "4a0a20", "ff3a4a", "ff9a3a", "16030e", "ff6a7a"],
		["08060e", "1a0a14", "ff5a1a", "ffd060", "060408", "ff8a3a"]]],
}
## Sky body per variant (generic): [x 0..1, y 0..1, radius, kind (0 none, 1 sun, 2 moon), body colour, glow colour, glow strength]
const _BODY := [
	[0.16, 0.76, 0.05, 1, "ffd8a8", "ffb88a", 0.28],
	[0.8, 0.13, 0.045, 1, "fff8e0", "fff2c0", 0.22],
	[0.84, 0.77, 0.065, 1, "ff9a5a", "ff8a5a", 0.3],
	[0.24, 0.15, 0.042, 2, "eef2ff", "a8c0ff", 0.18],
]
## Per-theme sky body overrides: [x, y, r, kind] per variant (null = generic).
const _BODY_OVR := {
	"ocean": [[0.5, 0.0, 0.0, 0], [0.5, 0.0, 0.0, 0], [0.5, 0.0, 0.0, 0], [0.5, 0.0, 0.0, 0]],
	"galaxy": [[0.2, 0.0, 0.0, 0], [0.2, 0.0, 0.0, 0], [0.2, 0.0, 0.0, 0], [0.2, 0.0, 0.0, 0]],
	"lava": [[0.7, 0.0, 0.0, 0], [0.7, 0.0, 0.0, 0], [0.7, 0.0, 0.0, 0], [0.7, 0.0, 0.0, 0]],
	"crystal": [[0.3, 0.0, 0.0, 0], [0.5, 0.0, 0.0, 0], [0.7, 0.0, 0.0, 0], [0.5, 0.0, 0.0, 0]],
	"neon": [[0.5, 0.37, 0.12, 1], [0.5, 0.27, 0.09, 1], [0.5, 0.35, 0.15, 1], [0.5, 0.0, 0.0, 0]],
	"sunset": [[0.5, 0.42, 0.13, 1], [0.5, 0.2, 0.12, 1], [0.5, 0.33, 0.17, 1], [0.38, 0.24, 0.055, 2]],
	"jungle": [[0.3, 0.2, 0.045, 1], [0.7, 0.0, 0.0, 0], [0.7, 0.2, 0.06, 1], [0.3, 0.16, 0.04, 2]],
	"bubble": [null, [0.78, 0.12, 0.05, 1], null, null],
	"aurora": [[0.24, 0.79, 0.045, 1], [0.78, 0.2, 0.04, 1], [0.8, 0.77, 0.06, 1], [0.76, 0.14, 0.035, 2]],
}
## Star visibility / night lights per variant; themes with their own star field use _STARS_OWN.
const _STARS := [0.15, 0.0, 0.35, 0.9]
const _STARS_OWN := {"neon": [0.55, 0.3, 0.7, 1.0], "galaxy": [1.0, 1.0, 1.0, 1.0], "aurora": [0.45, 0.15, 0.6, 1.0],
	"ocean": [0.0, 0.0, 0.0, 0.0], "lava": [0.0, 0.0, 0.0, 0.0], "crystal": [0.0, 0.0, 0.0, 0.25]}
const _LIGHTS := [0.25, 0.0, 0.6, 1.0]
const _LIGHTS_OWN := {"neon": [0.7, 0.55, 0.85, 1.0], "lava": [0.5, 0.35, 0.7, 1.0], "crystal": [0.3, 0.15, 0.5, 1.0]}
## Sprite tint (ambient / near layer / weather) per variant, relative to the theme's default variant.
const _TINT := [Color(1.0, 0.95, 0.95), Color(1, 1, 1), Color(1.0, 0.9, 0.85), Color(0.8, 0.84, 1.0)]

static var _vcache: Dictionary = {}


static func default_variant(theme_id: String) -> int:
	return int((_VAR.get(theme_id, _VAR["candy"]) as Array)[0])


static func variant_count() -> int:
	return VARIANT_COUNT


## Background shader + sprite parameters of a theme variant (v < 0: the theme default).
## Keys: c_top, c_bottom, c_accent, c_accent2, c_land, c_rim, sky_body (Vector4), body_col, glow_col, stars,
## lights, c_fog, tint (sprite modulate), vignette.
static func variant_params(theme_id: String, v: int = -1) -> Dictionary:
	var id := theme_id if _VAR.has(theme_id) else "candy"
	var dv := default_variant(id)
	var vi := dv if v < 0 else clampi(v, 0, VARIANT_COUNT - 1)
	var key := "%s:%d" % [id, vi]
	if not _vcache.has(key):
		_vcache[key] = _build_variant(id, vi, dv)
	return (_vcache[key] as Dictionary).duplicate()


static func _build_variant(id: String, vi: int, dv: int) -> Dictionary:
	var pal: Array = (_VAR[id] as Array)[1][vi]
	var gb: Array = _BODY[vi]
	var b := [float(gb[0]), float(gb[1]), float(gb[2]), int(gb[3])]
	if _BODY_OVR.has(id) and (_BODY_OVR[id] as Array)[vi] != null:
		b = (_BODY_OVR[id] as Array)[vi]
	var top := Color(String(pal[0]))
	var bottom := Color(String(pal[1]))
	var glow := Color(String(gb[5]))
	glow.a = float(gb[6])
	var bc := Color(String(gb[4]))
	if int(b[3]) == 2:
		bc = Color("eef2ff")
		glow = Color("a8c0ff", 0.18)
	var stars: float = (_STARS_OWN[id] as Array)[vi] if _STARS_OWN.has(id) else float(_STARS[vi])
	var lights: float = (_LIGHTS_OWN[id] as Array)[vi] if _LIGHTS_OWN.has(id) else float(_LIGHTS[vi])
	var mid := top.lerp(bottom, 0.5)
	var dark := mid.get_luminance() < 0.3
	var fogc := mid.lerp(Color.WHITE, 0.22 if dark else 0.5)
	var land := Color(String(pal[4]))
	land.a = 0.92
	var tint: Color = Color.WHITE if vi == dv else _TINT[vi]
	if vi != dv and dv == 3:
		tint = Color.WHITE
	return {
		"c_top": top, "c_bottom": bottom,
		"c_accent": Color(String(pal[2])), "c_accent2": Color(String(pal[3])),
		"c_land": land, "c_rim": Color(String(pal[5])),
		"sky_body": Vector4(float(b[0]), float(b[1]), float(b[2]), float(b[3])),
		"body_col": bc, "glow_col": glow,
		"stars": stars, "lights": lights, "c_fog": fogc, "tint": tint,
	}
