extends "res://scripts/world/obstacles/wall_gap.gd"
## Thick wall with a narrow slot that requires squeezing. params: gx, gw (>= SQUEEZE_GAP), th.
## Telegraph: pulsing inward chevrons and a glowing slot so the "squeeze here" read is instant.


func _build() -> void:
	if not params.has("th"):
		params["th"] = 78.0
	super._build()
	display_name = "Squeeze Gate"


func _draw_extra() -> void:
	var w := Art.warning(style)
	var k := Art.pulse(t, 5.0)
	var y := th * 0.5 + 26.0
	for side: float in [-1.0, 1.0]:
		for i in 2:
			var off := gw * 0.5 + 30.0 + float(i) * 22.0 - k * 8.0
			var c := Vector2(gx + side * off, y)
			Art.chevron(self, c + Vector2(0, 2), Vector2(-side, 0), 16.0, Color(0, 0, 0, 0.18), 6.0)
			Art.chevron(self, c, Vector2(-side, 0), 16.0, Art.a(w, 0.55 + 0.45 * k - 0.25 * i), 5.0)
	# slot lips
	var lip := Art.solid_light(style).lightened(0.3)
	draw_line(Vector2(gx - gw * 0.5, -th * 0.5 + 8), Vector2(gx - gw * 0.5, th * 0.5 - 8), Art.a(lip, 0.7), 2.0, true)
	draw_line(Vector2(gx + gw * 0.5, -th * 0.5 + 8), Vector2(gx + gw * 0.5, th * 0.5 - 8), Art.a(lip, 0.7), 2.0, true)


func _draw_glow_back() -> void:
	super._draw_glow_back()
	var k := Art.pulse(t, 5.0)
	var c := Art.warning(style)
	Art.glow_segment(glow_back, Vector2(gx, -th * 0.5), Vector2(gx, th * 0.5), gw * 0.45, Art.a(c, 0.35 + 0.2 * k), Art.a(c, 0.0))
