extends "res://scripts/world/obstacles/obstacle_base.gd"
## Static soft block. params: x (centre), w, h, [y] (local centre offset), [r] corner radius.

var rect := Rect2()
var corner := 14.0
var skin: Dictionary = {}


func _build() -> void:
	display_name = "Jelly Block"
	hazard_kind = false
	var w: float = params.get("w", 160.0)
	var h: float = params.get("h", 80.0)
	var x: float = params.get("x", W * 0.5)
	var y: float = params.get("y", 0.0)
	rect = Rect2(x - w * 0.5, y - h * 0.5, w, h)
	corner = params.get("r", minf(20.0, minf(w, h) * 0.32))
	height = absf(y) * 2.0 + h + 30.0
	skin = Art.build_solid(Art.rrect(rect, corner), style, rseed)


func _draw() -> void:
	Art.draw_skin(self, skin, "body", t)


func _draw_glow_back() -> void:
	Art.draw_skin(glow_back, skin, "glow_back", t)


func _draw_glow_front() -> void:
	Art.draw_skin(glow_front, skin, "glow_front", t)


func _on_register(cw: CollisionWorld) -> void:
	add_box_solid(cw, rect, corner * 0.6)
