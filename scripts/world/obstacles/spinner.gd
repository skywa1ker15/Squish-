extends "res://scripts/world/obstacles/obstacle_base.gd"
## Rotating hazard bar(s) around a solid hub. params: cx, L (arm length from hub centre), arms (2..4),
## hw (bar half thickness), speed (rad/s, signed), phase, hub_r.

var cx := 360.0
var L := 150.0
var arms := 2
var hw := 13.0
var speed := 1.6
var phase := 0.0
var hub_r := 24.0
var hub_skin: Dictionary = {}


func _build() -> void:
	display_name = "Spinner Bar"
	hazard_kind = true
	cx = params.get("cx", W * 0.5)
	L = params.get("L", 150.0)
	arms = params.get("arms", 2)
	hw = params.get("hw", 13.0)
	speed = params.get("speed", 1.6)
	phase = params.get("phase", 0.0)
	hub_r = params.get("hub_r", 24.0)
	height = (L + hw * 1.6) * 2.0 + 20.0
	hub_skin = Art.build_solid(Art.circle_pts(Vector2.ZERO, hub_r, 26), style, rseed, {"deco": false, "bevel": 5.0})


func angle_at(time: float) -> float:
	return phase + speed * time


func _draw() -> void:
	var ang := angle_at(t)
	var c := Vector2(cx, 0)
	# motion-blur sweep behind each arm
	var trail := Art.hglow(style)
	for i in arms:
		var aa := ang + TAU * float(i) / float(arms)
		_sweep(c, aa, -signf(speed) * clampf(absf(speed) * 0.22, 0.2, 0.55), trail)
	for i in arms:
		var aa2 := ang + TAU * float(i) / float(arms)
		draw_set_transform(c, aa2, Vector2.ONE)
		Art.hazard_bar(self, hub_r * 0.6, L, hw, style, t)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	Art.draw_skin(self, hub_skin, "body", t, c)
	# bolt
	draw_circle(c, hub_r * 0.36, Art.solid_dark(style).darkened(0.2))
	draw_circle(c, hub_r * 0.22, Art.solid_light(style).lightened(0.3))
	draw_line(c + Vector2(-hub_r * 0.18, 0).rotated(ang), c + Vector2(hub_r * 0.18, 0).rotated(ang), Art.solid_dark(style), 2.5, true)


func _draw_glow_back() -> void:
	var ang := angle_at(t)
	var k := 0.6 + 0.4 * sin(t * 5.0)
	var gc := Art.hglow(style)
	var c := Vector2(cx, 0)
	for i in arms:
		var aa := ang + TAU * float(i) / float(arms)
		Art.glow_segment(glow_back, c + Vector2(hub_r, 0).rotated(aa), c + Vector2(L, 0).rotated(aa), hw * 3.2, Art.a(gc, 0.5 * k), Art.a(gc, 0.0))
	Art.draw_skin(glow_back, hub_skin, "glow_back", t, c)


func _draw_glow_front() -> void:
	Art.draw_skin(glow_front, hub_skin, "glow_front", t, Vector2(cx, 0))


func _on_register(cw: CollisionWorld) -> void:
	var ang := angle_at(t)
	var c := Vector2(cx, 0)
	for i in arms:
		var aa := ang + TAU * float(i) / float(arms)
		var a0 := c + Vector2(hub_r * 0.7, 0).rotated(aa)
		var a1 := c + Vector2(L - hw * 0.3, 0).rotated(aa)
		cw.add_hazard(Geo.capsule(g(a0), g(a1), hw * 1.05), self)
	# Tangential velocity of the hub surface is negligible; hub is a solid so the blob can't sit in the axle.
	cw.add_solid(Geo.circle(g(c), hub_r), self, solid_bounce, vel())


func _sweep(c: Vector2, aa: float, span: float, col: Color) -> void:
	var n := 8
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for k in n + 1:
		var f := float(k) / float(n)
		var a2 := aa + span * f
		var d := Vector2(cos(a2), sin(a2))
		var al := 0.3 * (1.0 - f) * (1.0 - f)
		pts.append(c + d * hub_r)
		cols.append(Art.a(col, al * 0.3))
		pts.append(c + d * L)
		cols.append(Art.a(col, al))
	for k in n:
		var b := k * 2
		idx.append_array(PackedInt32Array([b, b + 1, b + 2, b + 2, b + 1, b + 3]))
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), idx, pts, cols)
