extends Control
## Start-of-run coaching: an animated glove hand sweeping under the blob with a "Drag to move" pill,
## shown until the first touch. Also owns the one-time tutorial hint texts (seen flags in Save).
## Lives on the HUD layer; draws in viewport coordinates and ignores the mouse.

const Art := preload("res://scripts/game/game_art.gd")
const Pen := preload("res://scripts/game/hud_pen.gd")

## pattern hint -> [flag, text, icon, colour]
const HINTS := {
	"squeeze": ["tut_squeeze", "Pinch or hold SQUEEZE!", "squeeze", Color("3fd8b4")],
	"split": ["tut_split", "Tap SPLIT to cover both lanes!", "split", Color("9b6bff")],
	"safe": ["tut_safe", "Bubbles shield you & recharge!", "bolt", Color("5ab8ff")],
	"bounce": ["tut_bounce", "Bounce pads launch you up!", "star", Color("ffb020")],
	"magnet": ["tut_magnet", "Magnets pull - steer away!", "target", Color("ff7a59")],
	"laser": ["tut_laser", "Dodge when the laser fires!", "bolt", Color("ff6fa8")],
	"dash": ["tut_dash", "Hold SQUEEZE, release to DASH!", "squeeze", Color("ff7a59")],
	"jelly_wall": ["tut_jelly_wall", "DASH through jelly walls!", "star", Color("ff7a59")],
	"fever": ["tut_fever", "Fill FEVER to smash everything!", "flame", Color("ffc93c")],
}

var anchor := Vector2(360, 900)       ## blob position (hand sweeps below it)
var _t := 0.0
var _alpha := 0.0
var _active := false
var _trail := PackedVector2Array()
var _drawn := false
var pen: RefCounted = Pen.new()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func show_drag_hint(blob_pos: Vector2) -> void:
	anchor = blob_pos
	_active = true
	_t = 0.0


func hide_drag_hint() -> void:
	_active = false


func is_showing() -> bool:
	return _alpha > 0.01


## Returns [text, icon, colour] for a pattern hint the player hasn't seen yet (and marks it seen), else [].
static func take_hint(hint: String) -> Array:
	if not HINTS.has(hint):
		return []
	var h: Array = HINTS[hint]
	if Save.get_flag(h[0]):
		return []
	Save.set_flag(h[0], true)
	return [h[1], h[2], h[3]]


func _process(delta: float) -> void:
	var rdt := delta / maxf(Engine.time_scale, 0.01)
	_t += rdt
	_alpha = move_toward(_alpha, 1.0 if _active else 0.0, rdt * (2.5 if _active else 5.0))
	if _alpha > 0.0:
		var hp := _hand_pos(_t)
		_trail.append(hp)
		if _trail.size() > 18:
			_trail.remove_at(0)
		_drawn = true
		queue_redraw()
	elif _drawn:
		_drawn = false
		queue_redraw()


func _hand_pos(t: float) -> Vector2:
	var ph := t * 1.9
	var x := sin(ph) * 120.0
	var y := absf(cos(ph)) * -22.0
	var base := Vector2(clampf(anchor.x, 170.0, (size.x if size.x > 400.0 else 720.0) - 250.0), anchor.y + 112.0)
	return base + Vector2(x, y)


func _draw() -> void:
	if _alpha <= 0.01:
		return
	pen.begin(self)
	_draw_inner()
	pen.end()


func _draw_inner() -> void:
	var a := _alpha
	# dotted swipe trail
	for i in _trail.size():
		var k := float(i) / float(maxi(_trail.size() - 1, 1))
		pen.draw_circle(_trail[i] + Vector2(-6, -30), 3.0 + 6.0 * k, Color(1, 1, 1, 0.28 * k * a))
	var hp := _hand_pos(_t)
	var press := 0.5 + 0.5 * sin(_t * 3.8)
	pen.draw_arc(hp + Vector2(-6, -40), 18.0 + press * 16.0, 0, TAU, 32, Color(1, 1, 1, (1.0 - press) * 0.6 * a), 4.0, true)
	_draw_hand(hp, a)
	# pill
	var txt := "Drag anywhere to move"
	var tw := Art.text_width(txt, 34, 700)
	var pc := Vector2(clampf(anchor.x, tw * 0.5 + 40.0, (size.x if size.x > 400.0 else 720.0) - tw * 0.5 - 40.0), anchor.y - 150.0)
	var bob := sin(_t * 2.6) * 4.0
	var r := Rect2(pc + Vector2(-tw * 0.5 - 34, -34 + bob), Vector2(tw + 68, 68))
	Art.glossy_rrect(pen, r, 34.0, Color(Color("fff7fb"), 0.96 * a), Color(Art.C_PINK, a), a, a * 0.7)
	Art.text(pen, r.get_center(), txt, 34, Color(Art.C_TEXT, a), 0, Color.BLACK, 700)


## Cartoon glove pointing up; p = fingertip area.
func _draw_hand(p: Vector2, a: float) -> void:
	var outline := Color(0.29, 0.1, 0.27, a)
	var fill := Color(1, 1, 1, a)
	var shade := Color(Color("f1dcea"), a)
	var palm := Rect2(p + Vector2(-26, 0), Vector2(60, 56))
	# shadow
	pen.draw_colored_polygon(Art.rrect_pts(Rect2(palm.position + Vector2(5, 8), palm.size), 24), Color(0.2, 0.05, 0.18, 0.22 * a))
	# index finger
	var finger := Rect2(p + Vector2(-17, -46), Vector2(22, 62))
	pen.draw_colored_polygon(Art.rrect_pts(finger, 11), fill)
	pen.draw_polyline(Art.closed(Art.rrect_pts(finger, 11)), outline, 3.5, true)
	# folded fingers
	for i in 3:
		var fr := Rect2(p + Vector2(4 + i * 10.0, -8 + i * 3.0), Vector2(16, 30))
		pen.draw_colored_polygon(Art.rrect_pts(fr, 8), shade)
		pen.draw_polyline(Art.closed(Art.rrect_pts(fr, 8)), outline, 3.0, true)
	# palm
	var pp := Art.rrect_pts(palm, 24)
	pen.draw_colored_polygon(pp, fill)
	pen.draw_polyline(Art.closed(pp), outline, 3.5, true)
	# thumb
	var th := Art.ellipse_pts(p + Vector2(-26, 22), 11, 20, 0.6, 18)
	pen.draw_colored_polygon(th, fill)
	pen.draw_polyline(Art.closed(th), outline, 3.0, true)
	# cuff
	var cuff := Rect2(p + Vector2(-22, 50), Vector2(54, 16))
	pen.draw_colored_polygon(Art.rrect_pts(cuff, 7), Color(Art.C_PINK, a))
	pen.draw_polyline(Art.closed(Art.rrect_pts(cuff, 7)), outline, 3.0, true)
	pen.draw_colored_polygon(Art.ellipse_pts(finger.position + Vector2(8, 12), 4, 8, 0.0, 10), Color(1, 1, 1, 0.9 * a))
