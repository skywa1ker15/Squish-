class_name ScreenOverlay
extends CanvasLayer
## STUB (owner: visuals agent). layer = 5. Vignette, damage edge flash, full-screen flash, slow-mo tint.


func flash(_color: Color, _duration: float = 0.25) -> void:
	pass


func damage_pulse() -> void:
	pass


## 0 = normal, 1 = full slow-motion tint.
func set_slowmo(_amount: float) -> void:
	pass


## Edge glow while inside a safe zone (0..1).
func set_safe(_amount: float) -> void:
	pass
