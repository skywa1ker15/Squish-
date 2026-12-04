class_name BlobTrail
extends Node2D
## STUB (owner: blob agent). Trail renderer following one or more blobs. Draws in screen space.

var trail_id := "goo"


func setup(p_trail_id: String, _base_color: Color) -> void:
	trail_id = p_trail_id


## Called every frame per blob with its centre, radius and velocity.
func feed(_pos: Vector2, _radius: float, _velocity: Vector2, _dt: float, _slot: int = 0) -> void:
	pass


func clear() -> void:
	pass
