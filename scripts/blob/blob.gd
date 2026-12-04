class_name Blob
extends Node2D
## STUB (owner: blob agent). Soft-body jelly blob: simulation + rendering + face.
## Node stays at the origin of its parent (screen space); `points` are absolute screen coords.

signal impact(strength: float, pos: Vector2, normal: Vector2)  ## notable collision (speed px/s) for sfx/fx
signal death_finished                                         ## after play_death() animation

var radius := Tuning.BLOB_RADIUS          ## rest radius
var skin_id := "classic"
var eye_id := "classic"
var points := PackedVector2Array()        ## perimeter, screen coords
var center := Vector2.ZERO                ## centroid (screen)
var velocity := Vector2.ZERO              ## average velocity px/s
var target := Vector2.ZERO                ## control target (screen)
var driven := false                       ## true while a finger drives it
var squeeze_input := false                ## desired squeeze state
var squeeze := 0.0                        ## smoothed 0..1
var expression := "idle"                  ## idle|happy|excited|squint|surprised|hurt|dizzy|sleepy|determined
var blink_invuln := false                 ## renderer flickers while true
var look_dir := Vector2.ZERO              ## pupils direction override (ZERO = auto from velocity)
var in_safe_zone := false                 ## renderer adds a soft shield glow
var dead := false


func init_blob(pos: Vector2, p_radius: float, p_skin: String, p_eyes: String) -> void:
	radius = p_radius
	skin_id = p_skin
	eye_id = p_eyes
	center = pos
	target = pos


func set_skin(p_skin: String, p_eyes: String) -> void:
	skin_id = p_skin
	eye_id = p_eyes


func set_target(p: Vector2) -> void:
	target = p
	driven = true


func release() -> void:
	driven = false


## Simulate dt seconds (internally substepped) against cw.solids / cw.bouncers / cw.fields / cw.bounds.
func step(_dt: float, _cw: CollisionWorld) -> void:
	pass


func teleport(p: Vector2) -> void:
	center = p
	target = p


func apply_impulse(_v: Vector2) -> void:
	pass


## Radial bulge (gulp when absorbing a droplet). strength ~1.
func gulp(_strength: float = 1.0) -> void:
	pass


func get_area() -> float:
	return PI * radius * radius


func get_rest_area() -> float:
	return PI * radius * radius


## Current area / current target area (1 = relaxed, < CRUSH_RATIO = crushed).
func compression() -> float:
	return 1.0


func get_width() -> float:
	return radius * 2.0


func set_expression(expr: String, _duration: float = 0.6) -> void:
	expression = expr


func play_spawn() -> void:
	pass


func play_merge_wobble() -> void:
	pass


func play_death() -> void:
	dead = true
	death_finished.emit()
