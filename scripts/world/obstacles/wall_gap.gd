extends "res://scripts/world/obstacles/obstacle_base.gd"
## Full-width soft wall with one gap. params: gx (gap centre), gw (gap width), th (thickness).

var left := Rect2()
var right := Rect2()
var gx := 360.0
var gw := 220.0
var th := 64.0
var skins: Array = []


func _build() -> void:
	display_name = "Wall"
	hazard_kind = false
	gx = params.get("gx", W * 0.5)
	gw = params.get("gw", 220.0)
	th = params.get("th", 64.0)
	height = th + 30.0
	left = Rect2(-90.0, -th * 0.5, gx - gw * 0.5 + 90.0, th)
	right = Rect2(gx + gw * 0.5, -th * 0.5, W + 90.0 - (gx + gw * 0.5), th)
	skins.clear()
	var rad := minf(th * 0.5, 24.0)
	for r in [left, right]:
		var rr: Rect2 = r
		if rr.size.x > 2.0:
			skins.append(Art.build_solid(Art.rrect(rr, rad), style, rseed + skins.size()))


func _draw() -> void:
	for s in skins:
		Art.draw_skin(self, s, "body", t)
	_draw_extra()


func _draw_extra() -> void:
	pass


func _draw_glow_back() -> void:
	for s in skins:
		Art.draw_skin(glow_back, s, "glow_back", t)


func _draw_glow_front() -> void:
	for s in skins:
		Art.draw_skin(glow_front, s, "glow_front", t)


func _on_register(cw: CollisionWorld) -> void:
	var ch := minf(th * 0.5, 24.0) * 0.55
	if left.size.x > 2.0:
		add_box_solid(cw, left, ch)
	if right.size.x > 2.0:
		add_box_solid(cw, right, ch)
