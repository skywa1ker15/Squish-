extends Control
## A single capsule for the reveal: rarity-coloured top half, white bottom half, glossy. `open` (0..1) splits the
## halves apart (top flies up-left, bottom down-right) while they fade. `glow` adds a pulsing rarity halo.

var color := Color("ff6fa8"):
	set(v):
		color = v
		queue_redraw()
var open := 0.0:
	set(v):
		open = v
		queue_redraw()
var glow := 0.0:
	set(v):
		glow = v
		queue_redraw()
var radius := 90.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func setup(r: float, col: Color) -> void:
	radius = r
	color = col
	size = Vector2(r, r) * 2.0
	custom_minimum_size = size
	pivot_offset = size * 0.5


func _draw() -> void:
	var c := size * 0.5
	var r := radius
	if r < 2.0:
		return
	if glow > 0.0:
		for i in 3:
			draw_circle(c, r * (1.15 + i * 0.16), Color(color.lightened(0.3), glow * (0.22 - i * 0.06)))
	var a := 1.0 - clampf(open * 1.4 - 0.4, 0.0, 1.0)
	var top_off := Vector2(-0.35, -1.0) * open * r * 1.6
	var bot_off := Vector2(0.35, 1.0) * open * r * 1.2
	var rot_t := -open * 0.9
	var rot_b := open * 0.6
	# bottom (white) half
	_half(c + bot_off, r, rot_b, Color(1, 1, 1, a), Color("e6c3d6", a), false)
	# top (rarity) half
	_half(c + top_off, r, rot_t + PI, Color(color, a), Color(color.darkened(0.3), a), true)
	if open < 0.05:
		draw_line(c - Vector2(r, 0), c + Vector2(r, 0), color.darkened(0.25), r * 0.09, true)
		draw_arc(c, r, 0, TAU, 48, color.darkened(0.3), r * 0.07, true)


func _half(c: Vector2, r: float, rot: float, col: Color, rim: Color, shine: bool) -> void:
	var pts := PackedVector2Array()
	for i in 25:
		var ang := rot + PI * i / 24.0
		pts.append(c + Vector2(cos(ang), sin(ang)) * r)
	draw_colored_polygon(pts, col)
	draw_polyline(pts, rim, r * 0.06, true)
	if shine and col.a > 0.05:
		var hp := c + Vector2(-r * 0.38, -r * 0.45).rotated(rot - PI)
		draw_circle(hp, r * 0.17, Color(1, 1, 1, 0.8 * col.a))
		draw_circle(hp + Vector2(r * 0.22, -r * 0.06).rotated(rot - PI), r * 0.07, Color(1, 1, 1, 0.7 * col.a))
