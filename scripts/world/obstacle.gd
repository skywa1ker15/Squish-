class_name Obstacle
extends Node2D
## Base class for every obstacle. Instances are children of the LevelGenerator (the scrolling "World").
## Local coordinates: x in [0, Tuning.VIEW_W]; the World node is translated by the scroll offset.
## Subclasses (scripts/world/obstacles/*.gd, NO class_name, loaded with preload) override the _on_* hooks.

var kind := ""                 ## e.g. "spinner", "crusher" — matches the pattern library
var style: Dictionary = {}     ## ThemeStyles.get_style(theme_id)
var params: Dictionary = {}    ## pattern-specific parameters
var difficulty := 0.0          ## 0..Tuning.MAX_LEVEL at spawn time
var t := 0.0                   ## seconds since spawn (game time)
var height := 200.0            ## vertical extent in px (used by the generator for spacing/culling)
var scroll_speed := 0.0        ## current world scroll speed px/s (set by generator each tick)
var hazard_kind := true        ## true if this obstacle can hurt (for stats / death cause)
var display_name := "Obstacle" ## for death-cause text ("Spinning Blade")


func setup(p_params: Dictionary, p_style: Dictionary, p_difficulty: float) -> void:
	params = p_params
	style = p_style
	difficulty = p_difficulty
	_on_setup()


## Called by the generator every physics frame while the obstacle is alive.
func tick(dt: float) -> void:
	t += dt
	_on_tick(dt)
	queue_redraw()


## Push this obstacle's collision shapes into `cw`, in SCREEN coordinates (use to_global()).
## Solids should pass vel = Vector2(own_vx, own_vy + scroll_speed) so moving walls carry the blob.
func register(cw: CollisionWorld) -> void:
	_on_register(cw)


## Acceleration applied to blob points at screen position p (magnets etc.). Default none.
func field_force(_p: Vector2) -> Vector2:
	return Vector2.ZERO


## Environmental reaction: the blob hit this obstacle at screen point p with strength s (~0..1.5). Default none.
func bump(_p: Vector2, _s: float) -> void:
	pass


## Fever / dash smash at screen point p. Returns true if the obstacle broke (hazards, breakables). Default false.
func smash(_p: Vector2) -> bool:
	return false


## Local-space bounds used for culling.
func get_local_bounds() -> Rect2:
	return Rect2(0, -height * 0.5, Tuning.VIEW_W, height)


func _on_setup() -> void:
	pass


func _on_tick(_dt: float) -> void:
	pass


func _on_register(_cw: CollisionWorld) -> void:
	pass
