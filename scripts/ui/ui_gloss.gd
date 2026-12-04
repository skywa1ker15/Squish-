extends Control
## Glossy inner highlight drawn on top of a candy button face (child of the Button, ignores input).

var radius := 40
var depth := 8


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	show_behind_parent = false
	var b := get_parent() as BaseButton
	if b != null:
		b.button_down.connect(queue_redraw)
		b.button_up.connect(queue_redraw)
		b.mouse_entered.connect(queue_redraw)
		b.mouse_exited.connect(queue_redraw)
	resized.connect(queue_redraw)


func _draw() -> void:
	var b := get_parent() as BaseButton
	if b == null:
		return
	var pressed := b.get_draw_mode() == BaseButton.DRAW_PRESSED or b.get_draw_mode() == BaseButton.DRAW_HOVER_PRESSED
	var off := float(depth - depth / 3) if pressed else 0.0
	var w := size.x
	var face_h := size.y - depth
	if w < 20.0 or face_h < 20.0:
		return
	var a := 0.10 if b.disabled else 0.30
	# top gloss band
	var inset := clampf(minf(w, face_h) * 0.09, 6.0, 16.0)
	var r := Rect2(inset, off + inset * 0.55, w - inset * 2.0, face_h * 0.36)
	var sb := StyleBoxFlat.new()
	var rr := int(minf(float(radius) - inset * 0.6, r.size.y * 0.5))
	sb.set_corner_radius_all(maxi(rr, 4))
	sb.corner_detail = 10
	sb.bg_color = Color(1, 1, 1, a)
	sb.anti_aliasing_size = 1.5
	draw_style_box(sb, r)
	# tiny specular dot near the top-left
	var dot_r := clampf(face_h * 0.06, 3.0, 7.0)
	var c := Vector2(inset + rr * 0.6 + dot_r * 1.4, off + inset * 0.55 + r.size.y * 0.5)
	if w > 140.0:
		draw_circle(c, dot_r, Color(1, 1, 1, a * 1.6))
