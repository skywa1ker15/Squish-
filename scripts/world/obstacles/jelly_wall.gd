extends "res://scripts/world/obstacles/obstacle_base.gd"
## Breakable jelly slab (solid). A squish dash or fever smash pops it into jelly debris + a burst of droplets.
## params: x0, x1 (horizontal extent, local; may run past the screen edges), th (thickness),
##         [drops] (droplets released when broken, default 6), [rare] (bool: one of them is rare).
## Patterns place it as a CHOICE: dash through for the reward, or steer / squeeze around via the free gap.

var rect := Rect2()
var th := 70.0
var drops := 6
var rare := false
var jelly := Color("7fe0ff")


func _build() -> void:
	display_name = "Jelly Wall"
	hazard_kind = false
	breakable = true
	var x0: float = params.get("x0", 0.0)
	var x1: float = params.get("x1", 400.0)
	th = params.get("th", 70.0)
	drops = params.get("drops", 6)
	rare = params.get("rare", false)
	rect = Rect2(minf(x0, x1), -th * 0.5, absf(x1 - x0), th)
	height = th + 40.0
	var vis_l := maxf(rect.position.x, 0.0)
	var vis_r := minf(rect.end.x, W)
	pivot = Vector2((vis_l + vis_r) * 0.5, 0)
	squish_axes = Vector2(0.6, 1)
	breathe = 0.03
	lean_amt = 4.0
	var cols: Variant = style.get("droplet_colors", [])
	# a saturated, candy-bright version of the theme's first droplet colour (reads as "edible jelly")
	# (skip yellows/olives: translucent dark-shaded yellow reads as mud)
	var base := Color("ff7ac8")
	var best := -1.0
	if cols is Array:
		for c in cols:
			if c is Color and ((c as Color).h < 0.09 or (c as Color).h > 0.22) and (c as Color).s > best:
				best = (c as Color).s
				base = c
	jelly = Color.from_hsv(base.h, clampf(base.s, 0.5, 0.72), maxf(base.v, 0.95))
	set_mesh(Art.cached(["jelly", Art.sid(style), jelly, rect, rseed % 4, Tuning.quality], _build_mesh))


func _build_mesh(m: RefCounted) -> void:
	var r := rect
	var rad := minf(th * 0.45, 26.0)
	var pts := Art.rrect(r, rad, 6)
	var lit := jelly.lightened(0.45)
	var deep := jelly.darkened(0.25)
	if Tuning.quality >= 1:
		m.set_fx(2.4, 0.0, Art.gflags(style))
		m.line(pts, Art.a(jelly, 0.45), 14.0, true)
		m.reset_fx()
	m.convex(Art.shifted(pts, Vector2(0, 7)), Color(deep.darkened(0.5), 0.25))
	m.gpoly(pts, Art.vgrad(pts, Art.a(lit, 0.78), Art.a(deep, 0.86)))
	var inner := Art.rrect(r.grow(-7.0), maxf(2.0, rad - 7.0), 5)
	m.gpoly(inner, Art.vgrad(inner, Art.a(Color.WHITE, 0.32), Art.a(jelly, 0.0)))
	# suspended bubbles + a trapped gem hinting the reward inside
	var rng := RandomNumberGenerator.new()
	rng.seed = rseed % 4 * 131 + 7
	var nb := int(clampf(r.size.x / 60.0, 3, 12))
	for i in nb:
		var p := Vector2(rng.randf_range(r.position.x + 18, r.end.x - 18), rng.randf_range(-th * 0.3, th * 0.3))
		if p.x < 8.0 or p.x > W - 8.0:
			continue
		var br := rng.randf_range(3.0, 7.5)
		m.circle(p, br, Art.a(Color.WHITE, 0.28), 10)
		m.circle(p + Vector2(-br * 0.3, -br * 0.3), br * 0.35, Art.a(Color.WHITE, 0.8), 6)
	# diagonal "breakable" stripes
	var x := maxf(r.position.x, 0.0) + 22.0
	while x < minf(r.end.x, W) - 22.0:
		m.seg(Vector2(x, th * 0.28), Vector2(x + 14.0, -th * 0.28), Art.a(Color.WHITE, 0.22), 5.0)
		x += 34.0
	# dash glyph (lightning bolt) — pulses so it reads as "smash me"
	var c := Vector2((maxf(r.position.x, 0.0) + minf(r.end.x, W)) * 0.5, 0)
	var bolt := PackedVector2Array([c + Vector2(4, -20), c + Vector2(-9, 3), c + Vector2(-1, 3), c + Vector2(-5, 20), c + Vector2(9, -4), c + Vector2(1, -4)])
	m.poly(Art.shifted(bolt, Vector2(0, 2)), Color(deep.darkened(0.4), 0.5))
	m.set_fx(4.0, 0.0, 0)
	m.poly(bolt, Color(1, 1, 1, 0.95))
	m.reset_fx()
	m.line(bolt, Art.a(deep.darkened(0.3), 0.9), 1.6, true)
	# gloss + rim
	var gl := Rect2(r.position.x + 14.0, -th * 0.5 + 6.0, r.size.x - 28.0, th * 0.18)
	if gl.size.x > 10.0:
		var gp := Art.rrect(gl, gl.size.y * 0.5, 4)
		m.gpoly(gp, Art.vgrad(gp, Color(1, 1, 1, 0.6), Color(1, 1, 1, 0.1)))
		m.set_fx(0.0, 0.0, MK.FX_GLINT)
		m.poly(gp, Color(1, 1, 1, 0.95))
		m.reset_fx()
	m.line(pts, Art.a(deep.darkened(0.35), 0.95), 2.5, true)


func get_smash_color() -> Color:
	return jelly


func _debris_points() -> PackedVector2Array:
	var pts := PackedVector2Array()
	var l := maxf(rect.position.x, 10.0)
	var rr := minf(rect.end.x, W - 10.0)
	for i in 6:
		pts.append(Vector2(lerpf(l, rr, (float(i) + 0.5) / 6.0), (-0.25 if i % 2 == 0 else 0.25) * th))
	return pts


func _spawn_debris(lp: Vector2) -> void:
	super._spawn_debris(lp)
	# jelly-coloured chunks only (no hazard colours)
	for d in _debris:
		d[5] = jelly.lerp(Color.WHITE, randf() * 0.4)


func _on_smash(lp: Vector2) -> void:
	if host != null and host.has_method("burst_drops"):
		var l := maxf(rect.position.x, 30.0)
		var rr := minf(rect.end.x, W - 30.0)
		var c := Vector2(clampf(lp.x, l, rr), 0)
		host.burst_drops(position + c, drops, "rare" if rare else "", (rr - l) * 0.5)


func _on_register(cw: CollisionWorld) -> void:
	cw.add_solid(box_shape(rect, minf(th * 0.45, 26.0) * 0.6), self, maxf(solid_bounce, 0.55), vel())
