extends "res://scripts/world/obstacles/obstacle_base.gd"
## Solid base with rows of spikes along some of its edges.
## params: rect (Rect2, local), edges (Array of {"dir": "up"|"down"|"left"|"right", "from": float, "to": float}),
##         sh (spike height). from/to are coordinates along the edge (x for up/down, y for left/right);
##         omitted => whole edge.

var rect := Rect2()
var sh := 24.0
var rows: Array = []        ## {"a": Vector2, "b": Vector2, "n": Vector2}
var skin: Dictionary = {}
var corner := 10.0


func _build() -> void:
	display_name = "Spikes"
	hazard_kind = true
	rect = params.get("rect", Rect2(-80, -30, 260, 60))
	sh = params.get("sh", 24.0)
	corner = minf(12.0, minf(rect.size.x, rect.size.y) * 0.3)
	rows.clear()
	var edges: Array = params.get("edges", [{"dir": "up"}])
	for e in edges:
		var d: String = e.get("dir", "up")
		var a := Vector2.ZERO
		var b := Vector2.ZERO
		var n := Vector2.UP
		match d:
			"up":
				a = Vector2(e.get("from", rect.position.x + corner), rect.position.y)
				b = Vector2(e.get("to", rect.end.x - corner), rect.position.y)
				n = Vector2.UP
			"down":
				a = Vector2(e.get("from", rect.position.x + corner), rect.end.y)
				b = Vector2(e.get("to", rect.end.x - corner), rect.end.y)
				n = Vector2.DOWN
			"left":
				a = Vector2(rect.position.x, e.get("from", rect.position.y + corner))
				b = Vector2(rect.position.x, e.get("to", rect.end.y - corner))
				n = Vector2.LEFT
			_:
				a = Vector2(rect.end.x, e.get("from", rect.position.y + corner))
				b = Vector2(rect.end.x, e.get("to", rect.end.y - corner))
				n = Vector2.RIGHT
		rows.append({"a": a, "b": b, "n": n})
	var top := rect.position.y - sh
	var bot := rect.end.y + sh
	height = maxf(absf(top), absf(bot)) * 2.0 + 20.0
	pivot = rect.get_center()
	squish_axes = Vector2(0.4, 0.6)
	breathe = 0.006
	lean_amt = 0.0
	skin = Art.build_solid(Art.rrect(rect, corner), style, rseed, {"deco": rect.size.x * rect.size.y > 2500.0})
	var m := Art.buf()
	if Tuning.quality >= 1:
		for r in rows:
			Art.spike_glow(m, r.a, r.b, r.n, sh, style)
	for r in rows:
		Art.spikes(m, r.a, r.b, r.n, sh, style)
	Art.add_skin(m, skin)
	set_mesh(m)


func _debris_points() -> PackedVector2Array:
	var pts := PackedVector2Array()
	for r in rows:
		for i in 4:
			pts.append((r.a as Vector2).lerp(r.b, (float(i) + 0.5) / 4.0) + (r.n as Vector2) * sh * 0.5)
	if pts.is_empty():
		pts.append(rect.get_center())
	return pts


func _on_register(cw: CollisionWorld) -> void:
	add_box_solid(cw, rect, corner * 0.6)
	for r in rows:
		cw.add_hazard(spike_hazard_poly(r.a, r.b, r.n, sh * 0.72), self)
