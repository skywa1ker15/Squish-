class_name Tuning
extends RefCounted

## Runtime graphics quality: 0 = low, 1 = medium, 2 = high. Set by the game's auto-scaler / Settings
## ("quality" setting: "auto" | "low" | "medium" | "high"). Every visual module scales particles/glows by it.
static var quality := 2
## Shared gameplay tuning. Every module reads numbers from here so balance lives in one place.

const VIEW_W := 720.0                 ## design width (height >= 1280, aspect "expand")
const VIEW_H := 1280.0

# --- Blob ---
const BLOB_RADIUS := 46.0             ## rest radius of the full blob
const BLOB_POINTS := 20               ## perimeter points of the soft body
const SPLIT_RADIUS_FACTOR := 0.72     ## each half after split (~ area/2)
const SQUEEZE_X := 0.5                ## squeezed rest-shape semi-axis scale (x)
const SQUEEZE_Y := 1.35               ## squeezed rest-shape semi-axis scale (y)
const DRAG_GAIN := 1.0                ## finger delta -> target delta (times sensitivity setting)
const MAX_BLOB_SPEED := 2600.0
const TOP_MARGIN_FRAC := 0.14         ## blob can't go above this fraction of screen height
const BOTTOM_KILL_MARGIN := 40.0      ## blob centre below screen bottom + this => pushed out (hit + respawn)
const CRUSH_RATIO := 0.38             ## area/rest_area below this for CRUSH_TIME => crushed (hit)
const CRUSH_TIME := 0.18
const HAZARD_MARGIN := 5.0            ## forgiveness: points must be this deep inside a hazard to count

# --- Health / energy ---
const MAX_HP := 3
const INVULN_TIME := 1.5
const ENERGY_MAX := 100.0
const ENERGY_START := 20.0
const SPLIT_COST := 35.0
const SPLIT_DURATION := 8.0
const SPLIT_COOLDOWN := 2.5
const SAFE_ZONE_ENERGY_PER_SEC := 14.0

# --- Scroll / difficulty ---
const SCROLL_BASE := 150.0            ## px/s at level 0
const SCROLL_PER_LEVEL := 21.0
const SCROLL_MAX := 430.0
const LEVEL_SECONDS := 18.0           ## seconds of survival per difficulty level
const MAX_LEVEL := 14
const GRACE_SECONDS := 6.0            ## start of run: droplets + harmless content only

# --- Droplets / scoring ---
const COMBO_WINDOW := 1.5             ## seconds between pickups to keep the combo
const COMBO_STEP := 5                 ## +0.5x multiplier every COMBO_STEP pickups
const COMBO_MAX_MULT := 5.0
const MULTI_DURATION := 8.0           ## "multi" droplet doubles all gains for this long
const DROPLET_SCORE := {"common": 10, "rare": 50, "multi": 25, "heart": 25}
const DROPLET_ENERGY := {"common": 4.0, "rare": 12.0, "multi": 6.0, "heart": 0.0}
const DROPLET_COINS := {"common": 0.2, "rare": 3.0, "multi": 1.0, "heart": 1.0}
const DISTANCE_SCORE_PER_PX := 0.1
const SCORE_MILESTONE := 1000
const MAGNET_RADIUS := 120.0          ## droplets drift toward a blob inside this radius

# --- Level geometry constraints (generator must respect) ---
const MIN_GAP := 160.0                ## narrowest passage that never requires squeezing
const SQUEEZE_GAP := 74.0             ## narrowest squeeze-only passage (squeezed width ~ 46)
const MIN_REACTION_TIME := 0.9        ## seconds between a hazard entering view and reaching the blob zone
const SIDE_MARGIN := 0.0              ## playfield spans the full width

# --- Feel ---
const HITSTOP := 0.06
const SLOWMO_SCALE := 0.35
const SLOWMO_TIME := 0.45             ## real seconds

# --- Overhaul: skill systems ---
const NEAR_MISS_DIST := 26.0          ## surface distance to a hazard that counts as a near miss
const NEAR_MISS_SCORE := 40
const NEAR_MISS_COOLDOWN := 0.6       ## per obstacle
const DASH_CHARGE_TIME := 0.35        ## squeeze held this long => release launches a dash
const DASH_SPEED := 1500.0
const DASH_TIME := 0.22
const DASH_COOLDOWN := 1.0
const FEVER_MAX := 100.0              ## fever meter filled by combos / near misses / perfects
const FEVER_TIME := 6.0               ## fever: smash through hazards, x3 droplets, golden blob
const ZONE_DISTANCE := 9000.0         ## px of scroll per zone (biome change mid-run)
const EVENT_INTERVAL := 38.0          ## seconds between random run events (after the first zone)

# --- v1.2 powerups (agent B) ---
const POWERUP_FIRST := 16.0           ## run seconds before the first power-up bubble can appear
const POWERUP_INTERVAL_MIN := 25.0    ## seconds between power-up spawns (random in [MIN, MAX])
const POWERUP_INTERVAL_MAX := 40.0
const POWERUP_PICK_RADIUS := 40.0     ## bubble collection radius (added to the blob radius)
const POWERUP_CLEARANCE := 40.0       ## min vertical distance between a bubble and any obstacle band / bounds
const POWERUP_WARN := 1.5             ## "about to end" warning (seconds left)
