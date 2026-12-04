class_name FxLayer
extends Node2D
## STUB (owner: visuals agent). Pooled particle/ring/text effects drawn in screen space (one canvas item).


func burst(_pos: Vector2, _color: Color, _count: int = 12, _speed: float = 260.0, _size: float = 8.0, _kind: String = "circle", _gravity: float = 0.0, _life: float = 0.6) -> void:
	pass


func ring(_pos: Vector2, _color: Color, _radius: float = 80.0, _width: float = 6.0, _life: float = 0.4) -> void:
	pass


## Goo splat (impacts, hits). normal = surface normal pointing away from the surface.
func splash(_pos: Vector2, _normal: Vector2, _color: Color, _amount: float = 1.0) -> void:
	pass


func float_text(_pos: Vector2, _text: String, _color: Color = Color.WHITE, _size: int = 40, _life: float = 0.9) -> void:
	pass


## Collection effect by cosmetic id (pop, confetti, stars, bubbles, hearts, fireworks).
func collect_effect(_effect_id: String, _pos: Vector2, _color: Color, _rare: bool = false) -> void:
	pass


## Big combo / milestone celebration (level 1..4 escalates).
func celebrate(_pos: Vector2, _level: int = 1) -> void:
	pass


func death_explosion(_pos: Vector2, _color: Color, _color2: Color) -> void:
	pass


func clear() -> void:
	pass
