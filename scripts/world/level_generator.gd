class_name LevelGenerator
extends Node2D
## STUB (owner: world agent). This node IS the scrolling World: game sets position.y = scroll distance.
## Obstacles (and the DropletField) are children; they are spawned ahead (above the screen, negative local y)
## and freed after scrolling below the screen.

signal pattern_started(pattern_id: String, first_time: bool, hint: String)  ## hint: "" or "squeeze"/"split"/...

var droplets: DropletField
var theme_id := "candy"
var modifier := "none"
var rng := RandomNumberGenerator.new()


func setup(p_seed: int, p_theme_id: String, p_modifier: String) -> void:
	rng.seed = p_seed
	theme_id = p_theme_id
	modifier = p_modifier


## Advance: tick obstacles, spawn ahead of `view` (screen rect), despawn below.
## difficulty: 0..Tuning.MAX_LEVEL (float). in_grace: true during the opening grace period.
func update_world(_dt: float, _scroll: float, _scroll_speed: float, _difficulty: float, _view: Rect2, _in_grace: bool) -> void:
	pass


## Rebuild collision data from obstacles near `view` into cw (does NOT clear cw.bounds).
func register_collisions(_cw: CollisionWorld, _view: Rect2) -> void:
	pass


func get_obstacles() -> Array:
	return []


func reset() -> void:
	pass
