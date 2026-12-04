class_name Tuning
extends RefCounted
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
