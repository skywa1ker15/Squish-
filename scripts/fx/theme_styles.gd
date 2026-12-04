class_name ThemeStyles
extends RefCounted
## STUB (owner: visuals agent). Visual definition of each world theme. All keys below MUST exist for every theme.
## Theme ids (fixed): candy, bubble, neon, ocean, galaxy, jungle, crystal, sunset, aurora, lava

const IDS := ["candy", "bubble", "neon", "ocean", "galaxy", "jungle", "crystal", "sunset", "aurora", "lava"]


static func get_style(_theme_id: String) -> Dictionary:
	return {
		"id": "candy",
		"bg_mode": 0,                          # int, background shader mode
		"bg_top": Color("ff9ec7"), "bg_bottom": Color("ffd9a8"), "bg_accent": Color("ffffff"),
		"solid": Color("8fd3ff"), "solid_light": Color("d6f1ff"), "solid_dark": Color("4a8fc9"),
		"hazard": Color("ff4d6d"), "hazard_glow": Color("ffb3c1"), "warning": Color("ffd23f"),
		"droplet_colors": [Color("5ef2d0"), Color("ffe066"), Color("c792ff")],
		"rare_color": Color("ffd700"),
		"text": Color("4a2040"),
		"ambient": "sprinkles",                # ambient particle kind
		"obstacle_style": "candy",             # ObstacleArt style id
		"obstacle_weights": {},                # kind -> weight multiplier for the generator
		"music": "candy",
	}
