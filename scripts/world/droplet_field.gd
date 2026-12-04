class_name DropletField
extends Node2D
## STUB (owner: world agent). Pooled energy droplets drawn in one canvas item. Child of the LevelGenerator,
## so droplet positions are World-local. Kinds: "common", "rare", "multi", "heart".

signal collected(kind: String, pos: Vector2, color: Color, blob: Blob)   ## pos in SCREEN coords


func setup(_theme_id: String, _seed: int) -> void:
	pass


func spawn(_kind: String, _local_pos: Vector2) -> void:
	pass


## Magnet attraction + collection against blobs (Array[Blob]); plays absorb animation; emits `collected`.
func update_field(_dt: float, _blobs: Array, _view: Rect2) -> void:
	pass


func active_count() -> int:
	return 0


func clear() -> void:
	pass
