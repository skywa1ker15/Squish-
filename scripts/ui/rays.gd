extends Control
## Slowly rotating sunburst rays + soft glow (behind unlock cards / rewards).

var color := Color(1, 1, 1, 0.35)
var ray_count := 14
var speed := 0.35
var _t := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	var r := maxf(size.x, size.y) * 0.75
	for i in ray_count:
		var a := _t * speed + TAU * i / ray_count
		var w := PI / ray_count * 0.55
		var pts := PackedVector2Array([c, c + Vector2.from_angle(a - w) * r, c + Vector2.from_angle(a + w) * r])
		var cols := PackedColorArray([color, Color(color, 0.0), Color(color, 0.0)])
		draw_polygon(pts, cols)
	# soft glow
	for k in 6:
		var rr := r * 0.42 * (1.0 - k / 6.0)
		draw_circle(c, rr, Color(1, 1, 1, 0.05))
