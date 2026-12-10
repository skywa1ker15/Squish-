extends Node
## Autoload "GameData" — static catalog of cosmetics, missions, achievements, daily modifiers.
##
## Item dictionaries (all kinds): {"id", "name", "price": int (coins, 0 = free/default),
##   "unlock": "default" | "coins" | "achievement:<id>" | "daily_streak:<n>" | "best_score:<n>" | "level:<n>" | "capsule",
##   "rarity": "common|rare|epic|legendary"}
## "capsule" items are exclusive to the Goo Capsule machine; "level:<n>" items are player-level rewards.
## kind "skin" adds:  "base": Color, "secondary": Color, "pattern": String, "gloss": 0..1, "translucency": 0..1, "glow": 0..1
##     patterns: solid, gradient, stripes, dots, stars, swirl, galaxy, rainbow, marble, checker, hearts, lava, glitter
## kind "eyes" adds:   "style": same as id
## kind "trail" adds:  "style": same as id, "colors": Array[Color] (empty => use skin colours)
## kind "effect" adds: "style": same as id
## kind "theme" adds:  "desc": String (visuals come from ThemeStyles)
## kind "hat" (v1.2) adds: "style": same as id, "color": Color, "color2": Color (drawn by blob_accessory.gd)
## v1.2 unlock "pass": Goo Pass season exclusive (granted by pass tiers, never sold).

const KINDS := ["skin", "eyes", "trail", "effect", "theme", "hat"]
const EYE_IDS := ["classic", "sleepy", "sparkle", "cyclops", "angry", "star", "heart", "shades", "dot", "googly"]
const TRAIL_IDS := ["goo", "sparkle", "bubbles", "rainbow", "flame", "stars", "hearts", "neon", "snow", "pixel"]
const EFFECT_IDS := ["pop", "confetti", "stars", "bubbles", "hearts", "fireworks"]
const THEME_IDS := ["candy", "bubble", "neon", "ocean", "galaxy", "jungle", "crystal", "sunset", "aurora", "lava"]
const DEFAULTS := {"skin": "classic", "eyes": "classic", "trail": "goo", "effect": "pop", "theme": "candy", "hat": "none"}
const HAT_IDS := ["none", "party", "bow", "beanie", "flower", "sprout", "catears", "headphones", "chef", "sunglasses",
	"tophat", "pirate", "horns", "wizard", "viking", "halo", "crown", "bunny", "propeller", "antenna", "jolly"]
## Daily modifiers: none, speed (1.3x scroll), tiny (0.8x blob radius), glass (1 HP), rich (2x droplets),
## split_frenzy (split cost 15), magnet_storm (more magnets), bouncy (more bounce pads, bouncier walls)
const MODIFIER_IDS := ["none", "speed", "tiny", "glass", "rich", "split_frenzy", "magnet_storm", "bouncy"]

const RARITIES := ["common", "rare", "epic", "legendary"]
const RARITY_COLORS := {
	"common": Color("5ab8ff"), "rare": Color("3fd8b4"), "epic": Color("b26bff"), "legendary": Color("ffb31a"),
}
const KIND_NAMES := {"skin": "Skin", "eyes": "Eyes", "trail": "Trail", "effect": "Effect", "theme": "Theme", "hat": "Hat"}

# ------------------------------------------------------------------------------------------------ cosmetics
# [id, name, rarity, price, unlock, base, secondary, pattern, gloss, translucency, glow]
const _SKINS := [
	["classic", "Bubblegum", "common", 0, "default", "ff7eb6", "ffd1e6", "solid", 0.85, 0.30, 0.0],
	["lime", "Lime Fizz", "common", 100, "coins", "a8ec4f", "1fd6a8", "gradient", 0.85, 0.30, 0.0],
	["blueberry", "Blueberry", "common", 120, "coins", "5a9dff", "dcefff", "dots", 0.80, 0.30, 0.0],
	["peach", "Peach Sorbet", "common", 150, "coins", "ffa27a", "fff0de", "stripes", 0.80, 0.25, 0.0],
	["lemon", "Lemon Drop", "common", 180, "coins", "ffd640", "fff6bd", "solid", 0.95, 0.35, 0.0],
	["grape", "Grape Jelly", "common", 220, "coins", "a57bff", "e2d3ff", "checker", 0.80, 0.35, 0.0],
	["mintchip", "Mint Chip", "rare", 350, "coins", "5fe3bf", "4a2e2a", "dots", 0.80, 0.25, 0.0],
	["cherry", "Cherry Crush", "rare", 400, "coins", "ff4d6d", "ffd3dc", "hearts", 0.90, 0.30, 0.0],
	["taffy", "Taffy Twist", "rare", 450, "coins", "ff8fd0", "8fe3ff", "swirl", 0.85, 0.25, 0.0],
	["seaglass", "Sea Glass", "rare", 500, "coins", "4fd6ff", "1f6fe0", "gradient", 0.95, 0.55, 0.1],
	["zebra", "Zebra Pop", "rare", 600, "coins", "34324a", "fdfbff", "stripes", 0.85, 0.15, 0.0],
	["moonstone", "Moonstone", "epic", 900, "coins", "ebe6ff", "9d8cff", "marble", 0.95, 0.45, 0.05],
	["disco", "Disco Diva", "epic", 1100, "coins", "d36bff", "ffe0ff", "glitter", 0.95, 0.30, 0.15],
	["rainbow", "Rainbow Gummy", "epic", 1300, "coins", "ff6fa8", "ffd23f", "rainbow", 0.90, 0.35, 0.05],
	["cosmic", "Cosmic Goo", "epic", 1600, "coins", "2c1d66", "ff7ae0", "galaxy", 0.90, 0.30, 0.35],
	["starlight", "Starlight", "rare", 0, "achievement:combo_25", "3a4bdb", "ffe680", "stars", 0.90, 0.25, 0.2],
	["ghosty", "Ghosty", "epic", 0, "achievement:nohit_60", "f4f1ff", "c3b8ff", "solid", 0.95, 0.75, 0.15],
	["magma", "Magma Melt", "epic", 0, "best_score:10000", "ff5a1f", "ffd23f", "lava", 0.80, 0.20, 0.55],
	["aurora", "Aurora Swirl", "legendary", 0, "daily_streak:5", "7affd6", "b48cff", "swirl", 0.95, 0.45, 0.3],
	["golden", "Golden Goo", "legendary", 3000, "coins", "ffc933", "fff3b0", "glitter", 1.0, 0.25, 0.4],
	# v1.1: animated legendary patterns, earned through player levels and the Goo Capsule (never sold for money)
	["obsidian", "Obsidian Vein", "epic", 0, "level:10", "241c33", "f5c565", "marble", 0.95, 0.2, 0.15],
	["rosequartz", "Rose Quartz", "epic", 0, "capsule", "ffb3d1", "ffffff", "marble", 1.0, 0.5, 0.1],
	["nebula", "Nebula Dream", "legendary", 0, "capsule", "160d3d", "3df5ff", "galaxy", 0.95, 0.3, 0.5],
	["inferno", "Inferno Core", "legendary", 0, "capsule", "5c0a24", "ffb01f", "lava", 0.85, 0.2, 0.65],
	["prism", "Prism Pop", "legendary", 0, "level:20", "8ff0ff", "ff8ad8", "rainbow", 1.0, 0.45, 0.25],
	["diamond", "Diamond Dust", "legendary", 0, "level:30", "c9ecff", "ffffff", "glitter", 1.0, 0.55, 0.35],
	# v1.2: expressive patterns (coins, capsule, levels, achievements) + Goo Pass season exclusives
	["gummy", "Gummy Bear", "common", 260, "coins", "ff4d5e", "ffb3a8", "solid", 1.0, 0.72, 0.05],
	["boba", "Boba Tea", "common", 300, "coins", "e8c39e", "3b2418", "dots", 0.85, 0.35, 0.0],
	["melon", "Melon Pop", "rare", 380, "coins", "ff6b81", "2b1a1f", "dots", 0.9, 0.3, 0.0],
	["candycane", "Candy Cane", "rare", 420, "coins", "ff3b4e", "fff4f4", "stripes", 0.95, 0.25, 0.0],
	["checkmate", "Checkmate", "rare", 520, "coins", "2a2840", "f5f3ff", "checker", 0.9, 0.2, 0.0],
	["camo", "Jelly Camo", "rare", 650, "coins", "5f7f3a", "c9d98a", "marble", 0.8, 0.2, 0.0],
	["carrara", "Carrara Marble", "rare", 700, "coins", "f4f1ec", "7d8399", "marble", 1.0, 0.3, 0.0],
	["glitterbomb", "Glitter Bomb", "epic", 1200, "coins", "ff3d9a", "ffe066", "glitter", 1.0, 0.3, 0.2],
	["holo", "Holo Foil", "epic", 1400, "coins", "c8f6ff", "ffb3f5", "rainbow", 1.0, 0.55, 0.2],
	["sweetheart", "Sweetheart", "epic", 0, "level:15", "ff86b8", "ffffff", "hearts", 0.95, 0.35, 0.15],
	["lavalamp", "Lava Lamp", "legendary", 0, "capsule", "6a2cff", "ff5fae", "lava", 0.95, 0.4, 0.5],
	["starrynight", "Starry Night", "legendary", 0, "capsule", "0b1a4a", "ffd23f", "galaxy", 0.95, 0.25, 0.45],
	["bossgoo", "Boss Buster", "epic", 0, "achievement:boss_1", "3a1f5c", "ff4d6d", "swirl", 0.9, 0.2, 0.35],
	["springfizz", "Spring Fizz", "epic", 0, "pass", "ffb3e6", "b6ffda", "swirl", 0.95, 0.4, 0.15],
	["tidal", "Tidal Wave", "epic", 0, "pass", "1fb2ff", "b5fbff", "gradient", 1.0, 0.55, 0.2],
	["alien", "Alien Goo", "epic", 0, "pass", "1b5e3a", "7affd6", "galaxy", 0.9, 0.3, 0.45],
	["frostbite", "Frostbite", "epic", 0, "pass", "cdeeff", "ffffff", "glitter", 1.0, 0.6, 0.3],
]

# [id, name, rarity, price, unlock, color, color2]  (v1.2 accessories; drawn in code by blob_accessory.gd)
const _HATS := [
	["none", "No Hat", "common", 0, "default", "ffffff", "ffffff"],
	["party", "Party Hat", "common", 120, "coins", "ff5fa2", "ffe14d"],
	["bow", "Big Bow", "common", 150, "coins", "ff4d7a", "ffffff"],
	["flower", "Daisy Clip", "common", 180, "coins", "ffffff", "ffcf3a"],
	["beanie", "Cozy Beanie", "common", 200, "coins", "4fb6ff", "fff4e0"],
	["sprout", "Little Sprout", "common", 0, "level:4", "5ccf4a", "2f8f3a"],
	["catears", "Cat Ears", "rare", 380, "coins", "4a3a5c", "ff9ec4"],
	["chef", "Chef's Toque", "rare", 400, "coins", "ffffff", "e6e0ee"],
	["headphones", "Headphones", "rare", 450, "coins", "34324a", "3fd8b4"],
	["sunglasses", "Forehead Shades", "rare", 500, "coins", "1e1b2e", "ff6fa8"],
	["tophat", "Top Hat", "rare", 550, "coins", "2b2438", "ff4d6d"],
	["pirate", "Pirate Hat", "epic", 850, "coins", "2a2233", "ffd23f"],
	["wizard", "Wizard Hat", "epic", 1000, "coins", "6a4bff", "ffe066"],
	["horns", "Little Devil", "epic", 0, "capsule", "ff3d4f", "8a0f2a"],
	["viking", "Viking Helm", "epic", 0, "achievement:chest_10", "a9b4c8", "fff0c8"],
	["halo", "Angel Halo", "legendary", 0, "capsule", "ffe36b", "fff8d0"],
	["crown", "Royal Crown", "legendary", 2500, "coins", "ffc933", "ff4d8d"],
	["bunny", "Bunny Ears", "epic", 0, "pass", "fff6fb", "ff9ec7"],
	["propeller", "Propeller Cap", "epic", 0, "pass", "3fb8ff", "ffd23f"],
	["antenna", "Alien Boppers", "epic", 0, "pass", "7affd6", "ff6fe0"],
	["jolly", "Jolly Cap", "epic", 0, "pass", "ff4057", "ffffff"],
]

# [id, name, rarity, price, unlock]
const _EYES := [
	["classic", "Classic", "common", 0, "default"],
	["sleepy", "Sleepyhead", "common", 100, "coins"],
	["dot", "Dot Dot", "common", 140, "coins"],
	["angry", "Grumpy", "rare", 250, "coins"],
	["heart", "Lovestruck", "rare", 320, "coins"],
	["star", "Starry-Eyed", "rare", 380, "coins"],
	["sparkle", "Anime Sparkle", "epic", 650, "coins"],
	["cyclops", "Cyclops", "epic", 800, "coins"],
	["shades", "Too Cool", "legendary", 1500, "coins"],
	["googly", "Googly", "epic", 0, "achievement:regular"],
]

# [id, name, rarity, price, unlock, colors]
const _TRAILS := [
	["goo", "Goo Drip", "common", 0, "default", []],
	["bubbles", "Bubbles", "common", 150, "coins", ["d9f6ff", "8fd8ff", "ffffff"]],
	["sparkle", "Sparkle Dust", "common", 200, "coins", ["fff6a8", "ffffff", "ffd23f"]],
	["snow", "Snowfall", "rare", 300, "coins", ["ffffff", "d8f3ff", "b9e6ff"]],
	["hearts", "Sweethearts", "rare", 380, "coins", ["ff6fa8", "ff9ec7", "ffd1e6"]],
	["stars", "Shooting Stars", "rare", 480, "coins", ["ffe680", "fff7d1", "ffc94d"]],
	["pixel", "8-Bit", "epic", 700, "coins", ["7dff8a", "3dfcff", "ff5ea8"]],
	["flame", "Fire Tail", "epic", 900, "coins", ["ffe14d", "ff8a2b", "ff3d3d"]],
	["neon", "Neon Glow", "epic", 0, "achievement:combo_50", ["3dfcff", "ff4ff8", "b26bff"]],
	["rainbow", "Rainbow Road", "legendary", 0, "best_score:20000", ["ff5e7e", "ffb13b", "ffe14d", "5ee08a", "4fc3ff", "a37bff"]],
]

# [id, name, rarity, price, unlock]
const _EFFECTS := [
	["pop", "Juicy Pop", "common", 0, "default"],
	["confetti", "Confetti", "common", 150, "coins"],
	["bubbles", "Fizz", "common", 220, "coins"],
	["stars", "Star Burst", "rare", 400, "coins"],
	["hearts", "Love Burst", "rare", 480, "coins"],
	["fireworks", "Fireworks", "epic", 950, "coins"],
]

# [id, name, rarity, price, unlock, desc]
const _THEMES := [
	["candy", "Candy Land", "common", 0, "default", "Sugar-coated hills and lollipop skies."],
	["bubble", "Bubble Bath", "common", 250, "coins", "Soap suds, rubber ducks and fizzy pops."],
	["ocean", "Ocean Deep", "rare", 450, "coins", "Glide past coral and glowing jellyfish."],
	["jungle", "Jungle Rush", "rare", 600, "coins", "Leafy vines, fireflies and wild greens."],
	["sunset", "Sunset Boulevard", "rare", 750, "coins", "Warm boulevard glow and palm silhouettes."],
	["crystal", "Crystal Caves", "epic", 950, "coins", "Shimmering gems deep underground."],
	["neon", "Neon Nights", "epic", 1200, "coins", "Synthwave grids and buzzing neon signs."],
	["aurora", "Aurora Peaks", "epic", 1400, "coins", "Dancing northern lights over icy peaks."],
	["galaxy", "Galaxy Drift", "legendary", 0, "achievement:survive_180", "Float through nebulae and stardust."],
	["lava", "Lava Lounge", "legendary", 0, "achievement:daily_7", "Bubbling magma and molten grooves."],
]

# ------------------------------------------------------------------------------------------------ modifiers
const _MODIFIERS := {
	"none": ["Classic", "No twists. Just you and the goo.", "star"],
	"speed": ["Turbo", "The world scrolls 30% faster.", "bolt"],
	"tiny": ["Tiny Blob", "You are 20% smaller. Squeeze anywhere!", "squeeze"],
	"glass": ["Glass Goo", "Only 1 heart. Don't get hit!", "heart"],
	"rich": ["Droplet Rain", "Twice as many droplets to grab.", "drop"],
	"split_frenzy": ["Split Frenzy", "Splitting costs only 15 energy.", "split"],
	"magnet_storm": ["Magnet Storm", "Spiky magnets pull from everywhere.", "target"],
	"bouncy": ["Super Bouncy", "More bounce pads, springier walls.", "sparkle"],
}

# ------------------------------------------------------------------------------------------------ missions
## kind: "run" (count within one run), "max" (best value within one run), "total" (cumulative over runs)
## event names match Progress.track() events, plus end-of-run events: games, score_sum, time_sum, daily, coins_run
const MISSIONS := [
	{"id": "droplets_run", "kind": "run", "event": "droplet", "desc": "Collect %s droplets in one run", "targets": [30, 60, 100, 160], "reward": 30, "icon": "drop"},
	{"id": "rares_run", "kind": "run", "event": "rare", "desc": "Grab %s golden droplets in one run", "targets": [2, 4, 7, 10], "reward": 35, "icon": "coin"},
	{"id": "splits_run", "kind": "run", "event": "split", "desc": "Split %s times in one run", "targets": [1, 3, 5, 8], "reward": 30, "icon": "split"},
	{"id": "squeeze_run", "kind": "run", "event": "squeeze_pass", "desc": "Squeeze through %s gaps in one run", "targets": [2, 4, 7, 10], "reward": 35, "icon": "squeeze"},
	{"id": "bounce_run", "kind": "run", "event": "bounce_pad", "desc": "Bounce on %s pads in one run", "targets": [2, 4, 6, 10], "reward": 30, "icon": "sparkle"},
	{"id": "multi_run", "kind": "run", "event": "multi", "desc": "Catch %s star droplets in one run", "targets": [1, 2, 3, 4], "reward": 35, "icon": "star"},
	{"id": "safe_run", "kind": "run", "event": "safe_zone", "desc": "Rest in %s safe bubbles in one run", "targets": [1, 2, 4, 6], "reward": 30, "icon": "heart"},
	{"id": "hearts_run", "kind": "run", "event": "heart", "desc": "Pick up %s hearts in one run", "targets": [1, 2, 3, 4], "reward": 40, "icon": "heart"},
	{"id": "merges_run", "kind": "run", "event": "merge", "desc": "Merge back together %s times in one run", "targets": [1, 2, 4, 6], "reward": 30, "icon": "split"},
	{"id": "score_run", "kind": "max", "event": "score", "desc": "Score %s points in one run", "targets": [800, 2000, 4000, 7000], "reward": 35, "icon": "star"},
	{"id": "combo_run", "kind": "max", "event": "combo", "desc": "Reach a %sx combo", "targets": [10, 20, 35, 60], "reward": 35, "icon": "bolt"},
	{"id": "time_run", "kind": "max", "event": "time", "desc": "Survive %s seconds in one run", "targets": [45, 90, 150, 240], "reward": 35, "icon": "clock"},
	{"id": "nohit_run", "kind": "max", "event": "no_hit_time", "desc": "Go %s seconds without getting hit", "targets": [20, 40, 75, 120], "reward": 40, "icon": "target"},
	{"id": "coins_run", "kind": "max", "event": "coins_run", "desc": "Earn %s Goo in one run", "targets": [20, 40, 70, 110], "reward": 35, "icon": "coin"},
	{"id": "droplets_total", "kind": "total", "event": "droplet", "desc": "Collect %s droplets", "targets": [150, 400, 900, 2000], "reward": 40, "icon": "drop"},
	{"id": "rares_total", "kind": "total", "event": "rare", "desc": "Grab %s golden droplets", "targets": [10, 25, 50, 100], "reward": 40, "icon": "coin"},
	{"id": "splits_total", "kind": "total", "event": "split", "desc": "Split %s times", "targets": [8, 20, 40, 80], "reward": 40, "icon": "split"},
	{"id": "squeeze_total", "kind": "total", "event": "squeeze_pass", "desc": "Squeeze through %s gaps", "targets": [10, 25, 50, 100], "reward": 40, "icon": "squeeze"},
	{"id": "bounce_total", "kind": "total", "event": "bounce_pad", "desc": "Bounce on %s pads", "targets": [10, 25, 50, 90], "reward": 40, "icon": "sparkle"},
	{"id": "safe_total", "kind": "total", "event": "safe_zone", "desc": "Rest in %s safe bubbles", "targets": [5, 12, 25, 40], "reward": 40, "icon": "heart"},
	{"id": "multi_total", "kind": "total", "event": "multi", "desc": "Catch %s star droplets", "targets": [5, 12, 25, 50], "reward": 40, "icon": "star"},
	{"id": "hearts_total", "kind": "total", "event": "heart", "desc": "Pick up %s hearts", "targets": [3, 6, 12, 20], "reward": 40, "icon": "heart"},
	{"id": "merges_total", "kind": "total", "event": "merge", "desc": "Merge back together %s times", "targets": [5, 12, 25, 50], "reward": 40, "icon": "split"},
	{"id": "combo10_total", "kind": "total", "event": "combo10", "desc": "Reach a 10x combo %s times", "targets": [2, 4, 8, 15], "reward": 45, "icon": "bolt"},
	{"id": "milestone_total", "kind": "total", "event": "milestone", "desc": "Pass %s score milestones", "targets": [3, 8, 15, 30], "reward": 40, "icon": "flag"},
	{"id": "games_total", "kind": "total", "event": "games", "desc": "Play %s games", "targets": [3, 6, 10, 15], "reward": 35, "icon": "play"},
	{"id": "score_total", "kind": "total", "event": "score_sum", "desc": "Score %s points in total", "targets": [5000, 15000, 40000, 90000], "reward": 45, "icon": "chart"},
	{"id": "time_total", "kind": "total", "event": "time_sum", "desc": "Play for %s seconds in total", "targets": [180, 480, 900, 1800], "reward": 40, "icon": "clock"},
	{"id": "daily_total", "kind": "total", "event": "daily", "desc": "Complete %s daily challenges", "targets": [1, 2, 3, 5], "reward": 60, "icon": "calendar"},
	{"id": "hits_dodge", "kind": "max", "event": "clean_score", "desc": "Score %s points without getting hit", "targets": [500, 1200, 2500, 4500], "reward": 45, "icon": "target"},
	# v1.1 skill systems. Optional template keys: "min_games" (offered only after N games), "unlock_stat"
	# (offered only once that lifetime stat is > 0, i.e. the player has seen the mechanic), "dynamic": "best"
	# (targets are multipliers of the player's best score, rounded to a nice number).
	{"id": "near_run", "kind": "run", "event": "near_miss", "desc": "Pull off %s near misses in one run", "targets": [4, 8, 14, 22], "reward": 35, "icon": "bolt", "min_games": 2},
	{"id": "near_total", "kind": "total", "event": "near_miss", "desc": "Pull off %s near misses", "targets": [15, 40, 90, 200], "reward": 40, "icon": "bolt", "min_games": 2},
	{"id": "dash_run", "kind": "run", "event": "dash", "desc": "Squish-dash %s times in one run", "targets": [2, 4, 7, 12], "reward": 30, "icon": "squeeze", "min_games": 2},
	{"id": "smash_run", "kind": "run", "event": "smash", "desc": "Smash %s obstacles in one run", "targets": [1, 3, 6, 10], "reward": 40, "icon": "skull", "min_games": 3},
	{"id": "smash_total", "kind": "total", "event": "smash", "desc": "Smash %s obstacles", "targets": [5, 15, 35, 70], "reward": 45, "icon": "skull", "min_games": 3},
	{"id": "perfect_run", "kind": "run", "event": "perfect", "desc": "Nail %s perfect squeezes in one run", "targets": [1, 2, 4, 6], "reward": 40, "icon": "target", "min_games": 3},
	{"id": "perfect_total", "kind": "total", "event": "perfect", "desc": "Nail %s perfect squeezes", "targets": [4, 10, 25, 50], "reward": 45, "icon": "target", "min_games": 3},
	{"id": "fever_run", "kind": "run", "event": "fever", "desc": "Go into FEVER %s times in one run", "targets": [1, 2, 3, 4], "reward": 45, "icon": "flame", "min_games": 3},
	{"id": "fever_total", "kind": "total", "event": "fever", "desc": "Go into FEVER %s times", "targets": [3, 8, 15, 30], "reward": 45, "icon": "flame", "min_games": 3},
	{"id": "zone_run", "kind": "max", "event": "zone_reached", "desc": "Reach zone %s in one run", "targets": [2, 3, 4, 5], "reward": 50, "icon": "flag", "unlock_stat": "total_zones"},
	{"id": "zone_total", "kind": "total", "event": "zone", "desc": "Travel into %s new zones", "targets": [2, 5, 10, 20], "reward": 45, "icon": "flag", "unlock_stat": "total_zones"},
	{"id": "event_run", "kind": "run", "event": "event", "desc": "Survive %s run events in one run", "targets": [1, 2, 3, 4], "reward": 45, "icon": "sparkle", "unlock_stat": "total_events"},
	{"id": "event_total", "kind": "total", "event": "event", "desc": "Survive %s run events", "targets": [3, 8, 15, 30], "reward": 45, "icon": "sparkle", "unlock_stat": "total_events"},
	{"id": "best_challenge", "kind": "max", "event": "score", "dynamic": "best", "desc": "High-score challenge: score %s", "targets": [0.6, 0.8, 0.95, 1.1], "reward": 50, "icon": "trophy", "min_games": 3},
	# v1.2: power-ups, adventure, chests, Goo Pass. "needs_adventure": offered only when Adventure mode exists.
	# chest / pass_tier / level_clear / stars / boss progress outside runs too (Progress meta events).
	{"id": "powerup_run", "kind": "run", "event": "powerup", "desc": "Grab %s power-ups in one run", "targets": [1, 2, 3, 5], "reward": 35, "icon": "magnet", "unlock_stat": "total_powerups"},
	{"id": "powerup_total", "kind": "total", "event": "powerup", "desc": "Grab %s power-ups", "targets": [5, 12, 25, 50], "reward": 40, "icon": "magnet", "unlock_stat": "total_powerups"},
	{"id": "clear_total", "kind": "total", "event": "level_clear", "desc": "Clear %s adventure levels", "targets": [1, 3, 5, 8], "reward": 50, "icon": "map", "needs_adventure": true},
	{"id": "stars_total", "kind": "total", "event": "stars", "desc": "Earn %s adventure stars", "targets": [3, 6, 10, 15], "reward": 50, "icon": "star", "needs_adventure": true},
	{"id": "boss_total", "kind": "total", "event": "boss", "desc": "Defeat %s bosses", "targets": [1, 1, 2, 3], "reward": 80, "icon": "skull", "needs_adventure": true, "unlock_stat": "total_level_clears"},
	{"id": "chest_total", "kind": "total", "event": "chest", "desc": "Open %s chests", "targets": [1, 2, 4, 6], "reward": 40, "icon": "chest", "min_games": 2},
	{"id": "pass_total", "kind": "total", "event": "pass_tier", "desc": "Climb %s Goo Pass tiers", "targets": [1, 2, 3, 5], "reward": 45, "icon": "ticket", "min_games": 2},
]

# ------------------------------------------------------------------------------------------------ achievements
## stat refers to a key of Progress.get_stats() (live values include the current run)
const ACHIEVEMENTS := [
	{"id": "first_squish", "name": "First Squish", "desc": "Play your first game", "stat": "games_played", "target": 1, "reward": 20},
	{"id": "regular", "name": "Regular", "desc": "Play 25 games", "stat": "games_played", "target": 25, "reward": 75},
	{"id": "devotee", "name": "Goo Devotee", "desc": "Play 100 games", "stat": "games_played", "target": 100, "reward": 200},
	{"id": "score_1k", "name": "Warming Up", "desc": "Score 1,000 points in one run", "stat": "best_score", "target": 1000, "reward": 25},
	{"id": "score_5k", "name": "High Flyer", "desc": "Score 5,000 points in one run", "stat": "best_score", "target": 5000, "reward": 75},
	{"id": "score_10k", "name": "Squish Master", "desc": "Score 10,000 points in one run", "stat": "best_score", "target": 10000, "reward": 150},
	{"id": "score_25k", "name": "Legend of Goo", "desc": "Score 25,000 points in one run", "stat": "best_score", "target": 25000, "reward": 400},
	{"id": "combo_10", "name": "Combo Starter", "desc": "Reach a 10x combo", "stat": "best_combo", "target": 10, "reward": 25},
	{"id": "combo_25", "name": "Combo Crafter", "desc": "Reach a 25x combo", "stat": "best_combo", "target": 25, "reward": 75},
	{"id": "combo_50", "name": "Chain Reaction", "desc": "Reach a 50x combo", "stat": "best_combo", "target": 50, "reward": 150},
	{"id": "combo_100", "name": "Unstoppable", "desc": "Reach a 100x combo", "stat": "best_combo", "target": 100, "reward": 400},
	{"id": "drops_500", "name": "Thirsty", "desc": "Collect 500 droplets", "stat": "total_droplets", "target": 500, "reward": 50},
	{"id": "drops_5000", "name": "Droplet Hoarder", "desc": "Collect 5,000 droplets", "stat": "total_droplets", "target": 5000, "reward": 200},
	{"id": "rares_50", "name": "Gold Digger", "desc": "Grab 50 golden droplets", "stat": "total_rares", "target": 50, "reward": 100},
	{"id": "splits_25", "name": "Double Trouble", "desc": "Split 25 times", "stat": "total_splits", "target": 25, "reward": 75},
	{"id": "splits_250", "name": "Mitosis", "desc": "Split 250 times", "stat": "total_splits", "target": 250, "reward": 200},
	{"id": "squeeze_50", "name": "Tight Squeeze", "desc": "Squeeze through 50 gaps", "stat": "total_squeezes", "target": 50, "reward": 75},
	{"id": "bounce_100", "name": "Boing Boing", "desc": "Bounce on 100 pads", "stat": "total_bounces", "target": 100, "reward": 75},
	{"id": "survive_60", "name": "Survivor", "desc": "Survive 60 seconds in one run", "stat": "longest_run", "target": 60, "reward": 50},
	{"id": "survive_180", "name": "Marathon", "desc": "Survive 3 minutes in one run", "stat": "longest_run", "target": 180, "reward": 200},
	{"id": "nohit_60", "name": "Untouchable", "desc": "Go 60 seconds without a hit", "stat": "best_no_hit", "target": 60, "reward": 150},
	{"id": "missions_10", "name": "Go-Getter", "desc": "Complete 10 missions", "stat": "missions_completed", "target": 10, "reward": 100},
	{"id": "missions_50", "name": "Mission Master", "desc": "Complete 50 missions", "stat": "missions_completed", "target": 50, "reward": 300},
	{"id": "daily_1", "name": "Daily Dabbler", "desc": "Complete a daily challenge", "stat": "daily_completed", "target": 1, "reward": 50},
	{"id": "daily_7", "name": "Daily Devotee", "desc": "Complete 7 daily challenges", "stat": "daily_completed", "target": 7, "reward": 250},
	{"id": "collector", "name": "Collector", "desc": "Own 15 cosmetics", "stat": "items_owned", "target": 15, "reward": 150},
	{"id": "near_100", "name": "Daredevil", "desc": "Pull off 100 near misses", "stat": "total_near_misses", "target": 100, "reward": 100},
	{"id": "near_1000", "name": "Hair's Breadth", "desc": "Pull off 1,000 near misses", "stat": "total_near_misses", "target": 1000, "reward": 300},
	{"id": "smash_50", "name": "Wrecking Ball", "desc": "Smash 50 obstacles", "stat": "total_smashes", "target": 50, "reward": 150},
	{"id": "perfect_25", "name": "Pixel Perfect", "desc": "Nail 25 perfect squeezes", "stat": "total_perfects", "target": 25, "reward": 150},
	{"id": "fever_10", "name": "Fever Pitch", "desc": "Go into FEVER 10 times", "stat": "total_fevers", "target": 10, "reward": 100},
	{"id": "zone_3", "name": "Explorer", "desc": "Reach zone 3 in one run", "stat": "best_zone", "target": 3, "reward": 100},
	{"id": "zone_6", "name": "World Tour", "desc": "Reach zone 6 in one run", "stat": "best_zone", "target": 6, "reward": 300},
	{"id": "events_10", "name": "Thrill Seeker", "desc": "Survive 10 run events", "stat": "total_events", "target": 10, "reward": 120},
	{"id": "level_10", "name": "Rising Star", "desc": "Reach player level 10", "stat": "player_level", "target": 10, "reward": 150},
	{"id": "level_25", "name": "Goo Veteran", "desc": "Reach player level 25", "stat": "player_level", "target": 25, "reward": 400},
	{"id": "capsule_10", "name": "Capsule Fan", "desc": "Open 10 Goo Capsules", "stat": "capsules_opened", "target": 10, "reward": 150},
	# v1.2
	{"id": "power_10", "name": "Powered Up", "desc": "Grab 10 power-ups", "stat": "total_powerups", "target": 10, "reward": 75},
	{"id": "power_100", "name": "Power Hungry", "desc": "Grab 100 power-ups", "stat": "total_powerups", "target": 100, "reward": 200},
	{"id": "upgrade_5", "name": "Fully Charged", "desc": "Upgrade a power-up to level 5", "stat": "best_powerup_level", "target": 5, "reward": 200},
	{"id": "clear_10", "name": "Adventurer", "desc": "Clear 10 adventure levels", "stat": "total_level_clears", "target": 10, "reward": 120},
	{"id": "clear_60", "name": "Globetrotter", "desc": "Clear 60 adventure levels", "stat": "total_level_clears", "target": 60, "reward": 400},
	{"id": "stars_30", "name": "Star Catcher", "desc": "Earn 30 adventure stars", "stat": "total_stars", "target": 30, "reward": 150},
	{"id": "stars_100", "name": "Superstar", "desc": "Earn 100 adventure stars", "stat": "total_stars", "target": 100, "reward": 300},
	{"id": "boss_1", "name": "Boss Buster", "desc": "Defeat a world boss", "stat": "total_bosses", "target": 1, "reward": 150},
	{"id": "boss_6", "name": "World Saver", "desc": "Defeat 6 world bosses", "stat": "total_bosses", "target": 6, "reward": 500},
	{"id": "chest_10", "name": "Treasure Hunter", "desc": "Open 10 chests", "stat": "chests_opened", "target": 10, "reward": 120},
	{"id": "chest_50", "name": "Hoarder", "desc": "Open 50 chests", "stat": "chests_opened", "target": 50, "reward": 300},
	{"id": "pass_10", "name": "Pass Climber", "desc": "Reach Goo Pass tier 10", "stat": "best_pass_tier", "target": 10, "reward": 100},
	{"id": "pass_40", "name": "Season Champion", "desc": "Reach Goo Pass tier 40", "stat": "best_pass_tier", "target": 40, "reward": 400},
	{"id": "weekly_5", "name": "Weekly Warrior", "desc": "Complete 5 weekly challenges", "stat": "weekly_completed", "target": 5, "reward": 150},
	{"id": "hats_5", "name": "Mad Hatter", "desc": "Own 5 hats", "stat": "hats_owned", "target": 5, "reward": 120},
]

# ------------------------------------------------------------------------------------------------ v1.2 meta
## Profile titles: [id, name, achievement id ("" = always unlocked)]. Shown under the level badge on the menu.
const TITLES := [
	["rookie", "Goo Rookie", ""], ["daredevil", "Daredevil", "near_100"], ["chain", "Chain Reactor", "combo_50"],
	["master", "Squish Master", "score_10k"], ["legend", "Legend of Goo", "score_25k"], ["untouchable", "Untouchable", "nohit_60"],
	["marathon", "Marathoner", "survive_180"], ["devotee", "Daily Devotee", "daily_7"], ["collector", "Collector", "collector"],
	["capsule", "Capsule Fan", "capsule_10"], ["treasure", "Treasure Hunter", "chest_10"], ["hatter", "Mad Hatter", "hats_5"],
	["powered", "Power Hungry", "power_100"], ["wrecker", "Wrecking Ball", "smash_50"], ["adventurer", "Adventurer", "clear_10"],
	["bossbuster", "Boss Buster", "boss_1"], ["saver", "World Saver", "boss_6"], ["superstar", "Superstar", "stars_100"],
	["champion", "Season Champion", "pass_40"], ["veteran", "Goo Veteran", "level_25"], ["weekly", "Weekly Warrior", "weekly_5"],
]

## Power-ups (ids per V12 §2): [id, name, desc, base seconds, icon, colour]. Upgrades 0..5 with coins only.
const POWERUPS := [
	["magnet", "Magnet", "Pulls nearby droplets to you", 8.0, "magnet", "ff5a6a"],
	["shield", "Shield", "Bubble that absorbs a hit", 15.0, "shield", "3fd8b4"],
	["double", "Double Up", "x2 score and droplets", 10.0, "double", "ffb31a"],
	["giant", "Giant Goo", "Grow huge and smash hazards", 6.0, "giant", "ff7a59"],
	["ghost", "Ghost", "Float through walls and hazards", 5.0, "ghost", "9b6bff"],
	["slowtime", "Slow-Mo", "The world slows to 60%", 6.0, "hourglass", "5ab8ff"],
]
const POWERUP_MAX := 5
## Coins to go from level i to i + 1.
const POWERUP_COSTS := [150, 300, 550, 900, 1400]

## Goo Pass: free, 40 tiers per 28-day season; seasons cycle through these themes (exclusive cosmetics).
const PASS_TIERS := 40
const PASS_TIER_XP := 150
const SEASON_DAYS := 28
const SEASON_EPOCH := {"year": 2026, "month": 1, "day": 5}   ## a Monday; season 1 starts here
const SEASONS := [
	{"name": "Sweet Start", "color": Color("ff6fa8"), "skin": "springfizz", "hat": "bunny"},
	{"name": "Splash Party", "color": Color("3fb8ff"), "skin": "tidal", "hat": "propeller"},
	{"name": "Goo From Beyond", "color": Color("3fd8a0"), "skin": "alien", "hat": "antenna"},
	{"name": "Frosty Fizz", "color": Color("7ab8ff"), "skin": "frostbite", "hat": "jolly"},
]
## Pass XP sources.
const PASS_XP := {"run": 20, "run_score_div": 250, "run_score_cap": 40, "mission": 25, "daily": 60, "star": 12,
	"login": 15, "weekly": 150, "level_clear": 20, "boss": 80}

## Chests: coins [min, max], item chance, item rarity odds (%), token chance, shop price. Duplicate items -> coins.
const CHESTS := {
	"common": {"name": "Goo Chest", "coins": [40, 80], "item": 0.3, "odds": {"common": 75.0, "rare": 22.0, "epic": 3.0},
		"token": 0.1, "price": 150, "color": Color("5ab8ff")},
	"rare": {"name": "Rare Chest", "coins": [110, 190], "item": 0.7, "odds": {"common": 40.0, "rare": 45.0, "epic": 13.0, "legendary": 2.0},
		"token": 0.4, "price": 400, "color": Color("3fd8b4")},
	"epic": {"name": "Epic Chest", "coins": [260, 420], "item": 1.0, "odds": {"rare": 55.0, "epic": 37.0, "legendary": 8.0},
		"token": 1.0, "price": 1000, "color": Color("b26bff")},
}
const CHEST_TYPES := ["common", "rare", "epic"]
const CHEST_DUPE_COINS := {"common": 40, "rare": 90, "epic": 200, "legendary": 450}
## Free chest: one every 4 hours, up to 2 stored. Its type is rolled with these odds.
const FREE_CHEST_SECONDS := 14400
const FREE_CHEST_MAX := 2
const FREE_CHEST_ODDS := {"common": 80.0, "rare": 18.0, "epic": 2.0}
## Adventure star milestones: a chest every 10 total stars (every 5th milestone is epic).
const STAR_CHEST_STEP := 10

## Shop: daily deals (3 cosmetics, discounted). Base price for items that have no coin price.
const DEAL_COUNT := 3
const DEAL_BASE_PRICE := {"common": 300, "rare": 650, "epic": 1300, "legendary": 2600}

## Weekly challenges (3 per week, progress over the whole week, claimed manually). targets: [normal, hard].
const WEEKLY := [
	{"id": "w_droplets", "event": "droplet", "desc": "Collect %s droplets", "targets": [500, 900], "icon": "drop"},
	{"id": "w_near", "event": "near_miss", "desc": "Pull off %s near misses", "targets": [60, 120], "icon": "bolt"},
	{"id": "w_games", "event": "games", "desc": "Play %s runs", "targets": [12, 20], "icon": "play"},
	{"id": "w_score", "event": "score_sum", "desc": "Score %s points in total", "targets": [25000, 50000], "icon": "chart"},
	{"id": "w_fever", "event": "fever", "desc": "Go into FEVER %s times", "targets": [5, 10], "icon": "flame"},
	{"id": "w_missions", "event": "mission", "desc": "Complete %s missions", "targets": [6, 10], "icon": "flag"},
	{"id": "w_powerup", "event": "powerup", "desc": "Grab %s power-ups", "targets": [10, 20], "icon": "magnet"},
	{"id": "w_chest", "event": "chest", "desc": "Open %s chests", "targets": [3, 5], "icon": "chest"},
	{"id": "w_smash", "event": "smash", "desc": "Smash %s obstacles", "targets": [15, 30], "icon": "skull"},
	{"id": "w_daily", "event": "daily", "desc": "Complete %s daily challenges", "targets": [3, 5], "icon": "calendar"},
	{"id": "w_stars", "event": "stars", "desc": "Earn %s adventure stars", "targets": [6, 12], "icon": "star", "needs_adventure": true},
	{"id": "w_clear", "event": "level_clear", "desc": "Clear %s adventure levels", "targets": [4, 8], "icon": "map", "needs_adventure": true},
]
## Rewards per weekly slot (slot 2 is the hard one).
const WEEKLY_REWARDS := [
	{"coins": 200, "pass_xp": 150},
	{"coins": 250, "pass_xp": 150, "tokens": 1},
	{"coins": 300, "pass_xp": 200, "chest": "rare"},
]
## Comeback gift after >= 3 days away.
const COMEBACK_MIN_DAYS := 3

# ------------------------------------------------------------------------------------------------ player level
## Titles earned at these levels (the highest reached is shown on the menu badge).
const LEVEL_TITLES := [
	[1, "Fresh Goo"], [3, "Wobbler"], [5, "Jelly Jumper"], [8, "Squeeze Scout"], [10, "Goo Guru"],
	[15, "Blob Boss"], [20, "Slime Star"], [25, "Jelly Legend"], [30, "Goo Overlord"], [40, "Mythic Gloop"],
	[50, "Eternal Ooze"],
]
## Badge colours by level tier (every 10 levels).
const LEVEL_TIER_COLORS := [Color("ff6fa8"), Color("3fd8b4"), Color("5ab8ff"), Color("b26bff"), Color("ffb31a"), Color("ff5a6a")]
## Extra capsule tokens at milestone levels (on top of the every-3-levels token).
const LEVEL_TOKEN_BONUS := {5: 1, 15: 1, 25: 2, 35: 2, 50: 3}

# ------------------------------------------------------------------------------------------------ goals / capsule
## Short-term high-score goal ladder (next rung above the best score is the menu's "Next goal").
const GOAL_LADDER := [1000, 2500, 5000, 7500, 10000, 15000, 20000, 25000, 30000, 40000, 50000, 60000, 75000, 100000]
const CAPSULE_PRICE := 150
## Rarity odds of the Goo Capsule (renormalised over the rarities that still have locked items). Shown in-game.
const CAPSULE_ODDS := {"common": 55.0, "rare": 30.0, "epic": 12.0, "legendary": 3.0}
## Pity: after this many capsules in a row without an epic/legendary, the next one is epic or better.
const CAPSULE_PITY := 10

const DAILY_LOGIN_COINS := [30, 40, 50, 60, 80, 100, 150]

var _catalog := {}   # kind -> Array[Dictionary]
var _index := {}     # kind -> {id: Dictionary}
var _mission_index := {}
var _ach_index := {}


func _init() -> void:
	_build()


func _build() -> void:
	var skins: Array = []
	for s in _SKINS:
		var d := _base(s[0], s[1], s[2], s[3], s[4])
		d["base"] = Color(s[5])
		d["secondary"] = Color(s[6])
		d["pattern"] = s[7]
		d["gloss"] = s[8]
		d["translucency"] = s[9]
		d["glow"] = s[10]
		skins.append(d)
	var eyes: Array = []
	for e in _EYES:
		var d := _base(e[0], e[1], e[2], e[3], e[4])
		d["style"] = e[0]
		eyes.append(d)
	var trails: Array = []
	for t in _TRAILS:
		var d := _base(t[0], t[1], t[2], t[3], t[4])
		d["style"] = t[0]
		var cols: Array[Color] = []
		for c in t[5]:
			cols.append(Color(c))
		d["colors"] = cols
		trails.append(d)
	var effects: Array = []
	for e in _EFFECTS:
		var d := _base(e[0], e[1], e[2], e[3], e[4])
		d["style"] = e[0]
		effects.append(d)
	var themes: Array = []
	for t in _THEMES:
		var d := _base(t[0], t[1], t[2], t[3], t[4])
		d["desc"] = t[5]
		themes.append(d)
	var hats: Array = []
	for h in _HATS:
		var d := _base(h[0], h[1], h[2], h[3], h[4])
		d["style"] = h[0]
		d["color"] = Color(h[5])
		d["color2"] = Color(h[6])
		hats.append(d)
	_catalog = {"skin": skins, "eyes": eyes, "trail": trails, "effect": effects, "theme": themes, "hat": hats}
	for k in _catalog:
		var idx := {}
		for it in _catalog[k]:
			idx[it["id"]] = it
		_index[k] = idx
	for m in MISSIONS:
		_mission_index[m["id"]] = m
	for a in ACHIEVEMENTS:
		_ach_index[a["id"]] = a


func _base(id: String, p_name: String, rarity: String, price: int, unlock: String) -> Dictionary:
	return {"id": id, "name": p_name, "price": price, "unlock": unlock, "rarity": rarity}


func items(kind: String) -> Array:
	return _catalog.get(kind, [])


func get_item(kind: String, id: String) -> Dictionary:
	var idx: Dictionary = _index.get(kind, {})
	if idx.has(id):
		return idx[id]
	return {"id": id, "name": id.capitalize(), "price": 0, "unlock": "default", "rarity": "common",
		"base": Color("ff7eb6"), "secondary": Color("ffd1e6"), "pattern": "solid", "gloss": 0.8, "translucency": 0.25, "glow": 0.0,
		"style": id, "colors": [], "desc": "", "color": Color.WHITE, "color2": Color.WHITE}


func has_item(kind: String, id: String) -> bool:
	return (_index.get(kind, {}) as Dictionary).has(id)


func modifier_info(id: String) -> Dictionary:
	var m: Array = _MODIFIERS.get(id, _MODIFIERS["none"])
	return {"id": id, "name": m[0], "desc": m[1], "icon": m[2]}


## Power-up definition {"id","name","desc","base","icon","color"} ({} if unknown).
func powerup_info(id: String) -> Dictionary:
	for p in POWERUPS:
		if p[0] == id:
			return {"id": p[0], "name": p[1], "desc": p[2], "base": float(p[3]), "icon": p[4], "color": Color(p[5])}
	return {}


## Effect of a power-up at an upgrade level (mirrors V12 §2): duration x(1 + 0.15 lvl); shield +1 hit at 3 and 5.
static func powerup_seconds(base: float, level: int) -> float:
	return base * (1.0 + 0.15 * clampi(level, 0, POWERUP_MAX))


static func powerup_effect_text(id: String, base: float, level: int) -> String:
	if id == "shield":
		var hits := 1 + (1 if level >= 3 else 0) + (1 if level >= 5 else 0)
		return "%d hit%s · %.1fs" % [hits, "s" if hits > 1 else "", powerup_seconds(base, level)]
	return "%.1fs" % powerup_seconds(base, level)


func season_info(season: int) -> Dictionary:
	var d: Dictionary = SEASONS[posmod(season, SEASONS.size())]
	return {"index": season, "number": season + 1, "name": d["name"], "color": d["color"], "skin": d["skin"], "hat": d["hat"]}


## Reward for a Goo Pass tier (grant_reward format). Seasonal exclusives at tiers 20 (skin) and 40 (hat).
func pass_reward(season: int, tier: int) -> Dictionary:
	var si := season_info(season)
	if tier >= PASS_TIERS:
		return {"item": {"kind": "hat", "id": si["hat"]}, "coins": 300}
	if tier == 20:
		return {"item": {"kind": "skin", "id": si["skin"]}}
	if tier % 10 == 0:
		return {"chest": "epic"}
	if tier % 5 == 0:
		return {"chest": "rare"}
	if tier % 4 == 2:
		return {"tokens": 1 if tier < 24 else 2}
	if tier % 7 == 0:
		return {"chest": "common"}
	return {"coins": 50 + tier * 5}


## Short label for a reward dictionary ("+120 Goo", "Rare Chest", "Bunny Ears hat"...).
func reward_label(r: Dictionary) -> String:
	var parts: Array = []
	if r.has("item"):
		var it: Dictionary = get_item(r["item"]["kind"], r["item"]["id"])
		parts.append("%s %s" % [it.get("name", ""), KIND_NAMES.get(r["item"]["kind"], "").to_lower()])
	if r.has("chest"):
		parts.append(str(CHESTS.get(r["chest"], CHESTS["common"])["name"]))
	if int(r.get("coins", 0)) > 0:
		parts.append("+%s Goo" % format_int(int(r["coins"])))
	if int(r.get("tokens", 0)) > 0:
		parts.append("+%d token%s" % [int(r["tokens"]), "s" if int(r["tokens"]) > 1 else ""])
	if int(r.get("pass_xp", 0)) > 0:
		parts.append("+%d Pass XP" % int(r["pass_xp"]))
	if int(r.get("xp", 0)) > 0:
		parts.append("+%d XP" % int(r["xp"]))
	return "  ·  ".join(parts)


## Main icon for a reward dictionary.
static func reward_icon(r: Dictionary) -> String:
	if r.has("item"):
		return "hat" if r["item"]["kind"] == "hat" else "shirt"
	if r.has("chest"):
		return "chest"
	if int(r.get("tokens", 0)) > 0:
		return "capsule"
	return "coin"


func weekly_template(id: String) -> Dictionary:
	for w in WEEKLY:
		if w["id"] == id:
			return w
	return {}


func title_info(id: String) -> Dictionary:
	for t in TITLES:
		if t[0] == id:
			return {"id": t[0], "name": t[1], "ach": t[2]}
	return {"id": "rookie", "name": "Goo Rookie", "ach": ""}


func mission_template(id: String) -> Dictionary:
	return _mission_index.get(id, {})


func achievement_info(id: String) -> Dictionary:
	return _ach_index.get(id, {})


func rarity_color(rarity: String) -> Color:
	return RARITY_COLORS.get(rarity, RARITY_COLORS["common"])


## Items whose unlock string equals `unlock` (e.g. "achievement:combo_25").
func items_with_unlock(unlock: String) -> Array:
	var out: Array = []
	for k in KINDS:
		for it in items(k):
			if it["unlock"] == unlock:
				out.append({"kind": k, "id": it["id"]})
	return out


## Human-readable requirement for a locked item.
func unlock_text(item: Dictionary) -> String:
	var u := str(item.get("unlock", "default"))
	if u == "coins":
		return "%s Goo" % format_int(int(item.get("price", 0)))
	if u.begins_with("achievement:"):
		var a := achievement_info(u.substr(12))
		if a.is_empty():
			return "Achievement"
		return "Achievement: %s" % a["name"]
	if u.begins_with("daily_streak:"):
		return "Daily challenge streak of %s days" % u.substr(13)
	if u.begins_with("best_score:"):
		return "Score %s in one run" % format_int(int(u.substr(11)))
	if u.begins_with("level:"):
		return "Reach player level %s" % u.substr(6)
	if u == "capsule":
		return "Goo Capsule, chests or shop deals"
	if u == "pass":
		return "Goo Pass season reward"
	return "Free"


func short_unlock_text(item: Dictionary) -> String:
	var u := str(item.get("unlock", "default"))
	if u.begins_with("achievement:"):
		return "Achievement"
	if u.begins_with("daily_streak:"):
		return "%s-day streak" % u.substr(13)
	if u.begins_with("best_score:"):
		return "Score %s" % compact_int(int(u.substr(11)))
	if u.begins_with("level:"):
		return "Level %s" % u.substr(6)
	if u == "capsule":
		return "Capsule"
	if u == "pass":
		return "Goo Pass"
	return unlock_text(item)


# ------------------------------------------------------------------------------------------------ level helpers

## XP needed to go from `level` to level + 1. Level 2 after the first run, then ~every 2-3 runs early, slower later.
static func xp_for_level(level: int) -> int:
	if level <= 1:
		return 50
	var l := float(level - 2)
	return int(round((150.0 + 80.0 * l + 5.0 * l * l) / 10.0) * 10)


static func level_title(level: int) -> String:
	var t: String = LEVEL_TITLES[0][1]
	for e in LEVEL_TITLES:
		if level >= int(e[0]):
			t = e[1]
	return t


static func level_color(level: int) -> Color:
	return LEVEL_TIER_COLORS[clampi((level - 1) / 10, 0, LEVEL_TIER_COLORS.size() - 1)]


## Rewards for reaching `level`: {"coins": int, "tokens": int, "items": Array[{"kind","id"}], "title": String}
func level_rewards(level: int) -> Dictionary:
	var coins := mini(40 + level * 10, 300)
	var tokens := 1 if level % 3 == 0 else 0
	tokens += int(LEVEL_TOKEN_BONUS.get(level, 0))
	var title := ""
	for e in LEVEL_TITLES:
		if int(e[0]) == level and level > 1:
			title = e[1]
	return {"coins": coins, "tokens": tokens, "items": items_with_unlock("level:%d" % level), "title": title}


## Next rung of the goal ladder above `score` (100k+ continues in 25k steps).
static func goal_above(score: int) -> int:
	for g in GOAL_LADDER:
		if int(g) > score:
			return int(g)
	var last: int = GOAL_LADDER[GOAL_LADDER.size() - 1]
	return last + (int((score - last) / 25000) + 1) * 25000


static func goal_reward(goal: int) -> int:
	return int(round((40.0 + goal / 100.0) / 5.0) * 5)


## Rounds a score target to a "nice" number (2 significant-ish digits).
static func nice_round(v: float) -> int:
	if v < 1000.0:
		return maxi(int(round(v / 100.0)) * 100, 100)
	if v < 10000.0:
		return int(round(v / 250.0)) * 250
	return int(round(v / 1000.0)) * 1000


static func format_int(n: int) -> String:
	var neg := n < 0
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if neg else "") + s + out


static func compact_int(n: int) -> String:
	if n >= 1000000:
		return "%.1fM" % (n / 1000000.0)
	if n >= 10000:
		return "%dk" % int(n / 1000)
	if n >= 1000:
		var k := n / 1000.0
		return ("%dk" % int(k)) if is_equal_approx(k, roundf(k)) else ("%.1fk" % k)
	return str(n)


static func format_time(seconds: float) -> String:
	var s := int(seconds)
	if s >= 3600:
		return "%dh %02dm" % [s / 3600, (s / 60) % 60]
	if s >= 60:
		return "%dm %02ds" % [s / 60, s % 60]
	return "%ds" % s
