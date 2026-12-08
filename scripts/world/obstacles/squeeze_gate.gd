extends "res://scripts/world/obstacles/wall_gap.gd"
## Thick wall with a narrow slot that requires squeezing. params: gx, gw (>= SQUEEZE_GAP), th.
## Telegraph: pulsing inward chevrons and a glowing slot so the "squeeze here" read is instant.
## Perfect-squeeze support: get_slot_center_x() / slot_y_range() in SCREEN coords.


func _build() -> void:
	if not params.has("th"):
		params["th"] = 78.0
	super._build()
	display_name = "Squeeze Gate"


func _build_extra(m: RefCounted) -> void:
	var w := Art.warning(style)
	var y := th * 0.5 + 26.0
	# slot glow (pulses on the GPU)
	if Tuning.quality >= 1:
		m.set_fx(5.0, 0.0, Art.gflags(style))
		m.glow_seg(Vector2(gx, -th * 0.5), Vector2(gx, th * 0.5), gw * 0.45, Art.a(w, 0.45), Art.a(w, 0.0))
		m.reset_fx()
	for side: float in [-1.0, 1.0]:
		for i in 2:
			var off := gw * 0.5 + 30.0 + float(i) * 22.0
			var c := Vector2(gx + side * off, y)
			m.chevron(c + Vector2(0, 2), Vector2(-side, 0), 16.0, Color(0, 0, 0, 0.18), 6.0)
			m.set_fx(5.0, -float(i) * 0.9, 0)
			m.chevron(c, Vector2(-side, 0), 16.0, Art.a(w, 0.95 - 0.25 * i), 5.0)
			m.reset_fx()
	# slot lips
	var lip := Art.solid_light(style).lightened(0.3)
	m.seg(Vector2(gx - gw * 0.5, -th * 0.5 + 8), Vector2(gx - gw * 0.5, th * 0.5 - 8), Art.a(lip, 0.7), 2.0)
	m.seg(Vector2(gx + gw * 0.5, -th * 0.5 + 8), Vector2(gx + gw * 0.5, th * 0.5 - 8), Art.a(lip, 0.7), 2.0)


## SCREEN-space x of the slot centre (perfect-squeeze detection; includes world scroll).
func get_slot_center_x() -> float:
	return to_global(Vector2(gx, 0)).x


## SCREEN-space Vector2(top_y, bottom_y) of the slot band (top < bottom).
func slot_y_range() -> Vector2:
	return Vector2(to_global(Vector2(gx, -th * 0.5)).y, to_global(Vector2(gx, th * 0.5)).y)


func slot_width() -> float:
	return gw
