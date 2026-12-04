extends CanvasLayer
## Autoload "Notify" — STUB (owner: meta agent). layer = 50. Queued toasts & unlock cards (process_mode ALWAYS).


func toast(_text: String, _color: Color = Color("ff6fa8"), _icon: String = "") -> void:
	pass


## Animated unlock card with live preview + confetti.
func unlock(_kind: String, _id: String) -> void:
	pass


func achievement(_title: String, _desc: String) -> void:
	pass


func mission_complete(_desc: String, _reward: int) -> void:
	pass
