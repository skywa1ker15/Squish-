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
	pivot = Vector2(gx, 0)
	squish_axes = Vector2(0, 1)
	breathe = 0.02
	left = Rect2(-90.0, -th * 0.5, gx - gw * 0.5 + 90.0, th)
	right = Rect2(gx + gw * 0.5, -th * 0.5, W + 90.0 - (gx + gw * 0.5), th)
	skins.clear()
	var rad := minf(th * 0.5, 24.0)
	for r in [left, right]:
		var rr: Rect2 = r
		if rr.size.x > 2.0:
			skins.append(Art.build_solid(Art.rrect(rr, rad), style, rseed + skins.size()))
	var m := Art.buf()
	for s in skins:
		Art.add_skin(m, s)
	_build_extra(m)
	set_mesh(m)


## Subclasses add static decorations (telegraph chevrons etc.) to the wall mesh.
func _build_extra(_m: RefCounted) -> void:
	pass


func _on_register(cw: CollisionWorld) -> void:
	var ch := minf(th * 0.5, 24.0) * 0.55
	if left.size.x > 2.0:
		add_box_solid(cw, left, ch)
	if right.size.x > 2.0:
		add_box_solid(cw, right, ch)
