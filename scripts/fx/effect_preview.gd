class_name EffectPreview
extends Control
## Loops a collect effect inside its rect for the collection screen: a droplet pops in, wobbles,
## then gets "collected" with the effect (every third loop is the golden rare version).

const U := preload("res://scripts/fx/fx_util.gd")
const LOOP := 1.2
const COLORS := [Color("2fe0bd"), Color("ff6fa8"), Color("5ab8ff"), Color("b583ff")]

var effect_id := "pop"

var _fx: FxLayer
var _t := 0.0
var _loop := 0
var _drop_col := Color("2fe0bd")
var _rare_next := false


func _init() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx = FxLayer.new()
	add_child(_fx)
	resized.connect(_layout)


func _ready() -> void:
	_layout()
	_t = LOOP * 0.55


func set_effect_id(p: String) -> void:
	effect_id = p
	if _fx != null:
		_fx.clear()
	_t = LOOP * 0.55
	_loop = 0


func _layout() -> void:
	var sz := size if size.x > 2.0 else custom_minimum_size
	var k := clampf(minf(sz.x, sz.y) / 240.0, 0.3, 1.5)
	_fx.scale = Vector2(k, k)
	_fx.position = sz * 0.5
	_fx.bounds = Rect2(-sz * 0.5 / k, sz / k)


func _process(delta: float) -> void:
	_t += minf(delta, 0.05)
	if _t >= LOOP:
		_t -= LOOP
		_fx.collect_effect(effect_id, Vector2.ZERO, _drop_col, _rare_next)
		_loop += 1
		_rare_next = _loop % 3 == 2
		_drop_col = COLORS[_loop % COLORS.size()]
	queue_redraw()


func _draw() -> void:
	var sz := size
	if sz.x < 4.0:
		return
	var c := sz * 0.5
	var u := minf(sz.x, sz.y)
	var tint := Color("ffd23f") if _rare_next else _drop_col
	_draw_stage(sz, u, tint)
	var tex := U.glow_tex()
	var hr := u * 0.42
	draw_texture_rect(tex, Rect2(c - Vector2(hr, hr), Vector2(hr, hr) * 2.0), false, Color(tint, 0.18))
	# the droplet: pops in after the burst, wobbles, gets sucked up at the end of the loop
	var k := _t / LOOP
	var s := 0.0
	if k > 0.25:
		var g := clampf((k - 0.25) / 0.18, 0.0, 1.0)
		s = g + 0.25 * sin(g * PI)
	if k > 0.9:
		s *= 1.0 - (k - 0.9) / 0.1
	if s <= 0.01:
		return
	var r := u * 0.075 * s
	var wob := 1.0 + 0.06 * sin(_t * 14.0)
	draw_set_transform(c + Vector2(0, sin(_t * 4.0) * u * 0.01), 0.0, Vector2(wob, 1.0 / wob))
	var pts := PackedVector2Array()
	pts.append(Vector2(0, -r * 1.85))
	for i in 15:
		var a := -PI * 0.5 + 0.72 + (TAU - 1.44) * float(i) / 14.0
		pts.append(Vector2(cos(a), sin(a)) * r)
	draw_colored_polygon(pts, tint)
	var cl := pts.duplicate()
	cl.append(pts[0])
	draw_polyline(cl, tint.darkened(0.35), maxf(r * 0.1, 1.0), true)
	draw_circle(Vector2(-0.32, -0.25) * r, r * 0.27, Color(1, 1, 1, 0.8))
	if _rare_next:
		var sp := U.sparkle()
		draw_set_transform(c + Vector2(r * 0.9, -r * 1.3), _t * 2.0, Vector2(r * 0.45, r * 0.45))
		draw_colored_polygon(sp, Color(1, 1, 0.85, 0.6 + 0.4 * sin(_t * 9.0)))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Rounded night "stage" so glows, white sparkles and confetti read on any card colour.
func _draw_stage(sz: Vector2, u: float, tint: Color) -> void:
	var rad := clampf(u * 0.14, 8.0, 28.0)
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	var top := Color("2b1850")
	var bot := Color("4a2780")
	var cs := [Vector2(sz.x - rad, rad), Vector2(sz.x - rad, sz.y - rad), Vector2(rad, sz.y - rad), Vector2(rad, rad)]
	for k in 4:
		for j in 7:
			var a := -PI * 0.5 + PI * 0.5 * float(k) + PI * 0.5 * float(j) / 6.0
			var p := (cs[k] as Vector2) + Vector2(cos(a), sin(a)) * rad
			pts.append(p)
			cols.append(top.lerp(bot, p.y / maxf(sz.y, 1.0)))
	draw_polygon(pts, cols)
	# spotlight + floor glow
	var tex := U.glow_tex()
	var c := sz * 0.5
	draw_texture_rect(tex, Rect2(c - Vector2(u, u) * 0.62, Vector2(u, u) * 1.24), false, Color(0.75, 0.55, 1.0, 0.25))
	draw_texture_rect(tex, Rect2(Vector2(c.x - u * 0.4, sz.y - u * 0.16), Vector2(u * 0.8, u * 0.26)), false, Color(tint, 0.25))
	# tiny static stars
	for i in 9:
		var sp := Vector2(fposmod(float(i) * 0.371 + 0.13, 1.0), fposmod(float(i) * 0.619 + 0.07, 1.0)) * sz
		var tw := 0.35 + 0.35 * sin(_t * 2.0 + float(i) * 1.7)
		draw_circle(sp, maxf(u * 0.006, 1.0), Color(1, 1, 1, tw))
	var cl := pts.duplicate()
	cl.append(pts[0])
	draw_polyline(cl, Color(1, 1, 1, 0.18), 2.0, true)
