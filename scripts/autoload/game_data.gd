extends Node
## Autoload "GameData" — STUB (owner: meta agent). Static catalog of cosmetics, missions, achievements, daily modifiers.
##
## Item dictionaries (all kinds): {"id", "name", "price": int (coins, 0 = free/default),
##   "unlock": "default" | "coins" | "achievement:<id>" | "daily_streak:<n>" | "best_score:<n>", "rarity": "common|rare|epic|legendary"}
## kind "skin" adds:  "base": Color, "secondary": Color, "pattern": String, "gloss": 0..1, "translucency": 0..1, "glow": 0..1
##     patterns: solid, gradient, stripes, dots, stars, swirl, galaxy, rainbow, marble, checker, hearts, lava, glitter
## kind "eyes" adds:   "style": same as id
## kind "trail" adds:  "style": same as id, "colors": Array[Color] (empty => use skin colours)
## kind "effect" adds: "style": same as id
## kind "theme" adds:  "desc": String (visuals come from ThemeStyles)

const KINDS := ["skin", "eyes", "trail", "effect", "theme"]
const EYE_IDS := ["classic", "sleepy", "sparkle", "cyclops", "angry", "star", "heart", "shades", "dot", "googly"]
const TRAIL_IDS := ["goo", "sparkle", "bubbles", "rainbow", "flame", "stars", "hearts", "neon", "snow", "pixel"]
const EFFECT_IDS := ["pop", "confetti", "stars", "bubbles", "hearts", "fireworks"]
const THEME_IDS := ["candy", "bubble", "neon", "ocean", "galaxy", "jungle", "crystal", "sunset", "aurora", "lava"]
const DEFAULTS := {"skin": "classic", "eyes": "classic", "trail": "goo", "effect": "pop", "theme": "candy"}
## Daily modifiers: none, speed (1.3x scroll), tiny (0.8x blob radius), glass (1 HP), rich (2x droplets),
## split_frenzy (split cost 15), magnet_storm (more magnets), bouncy (more bounce pads, bouncier walls)
const MODIFIER_IDS := ["none", "speed", "tiny", "glass", "rich", "split_frenzy", "magnet_storm", "bouncy"]


func items(_kind: String) -> Array:
	return []


func get_item(_kind: String, id: String) -> Dictionary:
	return {"id": id, "name": id.capitalize(), "price": 0, "unlock": "default", "rarity": "common",
		"base": Color("ff7eb6"), "secondary": Color("ffd1e6"), "pattern": "solid", "gloss": 0.8, "translucency": 0.25, "glow": 0.0,
		"style": id, "colors": [], "desc": ""}


func modifier_info(id: String) -> Dictionary:
	return {"id": id, "name": id.capitalize(), "desc": ""}
