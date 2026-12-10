extends "res://scripts/world/obstacles/obstacle_base.gd"
## Adventure course markers (no collision): params.mode
##   "finish":     full-width checkered goo ribbon between two striped posts with waving pennants.
##   "checkpoint": dashed glowing line + a flag pole on one side; the flag is grey until activate() raises it
##                 (flag climbs the pole, turns the theme accent colour, sparkles).
##   "arena":      warning-striped line announcing the boss arena (red skull pennants).
## params: mode, [active] (checkpoint already raised, e.g. after a checkpoint respawn), [side] ("left"/"right").
## Art: static mesh in `vis` (cached per theme/mode), pennants are rigid child parts animated by transforms;
## the checkpoint flag's rise/colour uses `fxp` only while animating.

const STRIP_H := 44.0
const CELL := 36.0

var mode := "finish"
var active := false
var fade_after := -1.0           ## arena: seconds until the marker fades away (-1 = stay)
var side := "left"
var _raise := 0.0           ## 0..1 checkpoint flag height
var _flash := 0.0
var flags: Array = []       ## pennant parts


func _build() -> void:
	mode = str(params.get("mode", "finish"))
	active = bool(params.get("active", false))
	side = str(params.get("side", "left"))
	display_name = "Finish" if mode == "finish" else ("Checkpoint" if mode == "checkpoint" else "Arena")
	hazard_kind = false
	height = 160.0
	pivot = Vector2(W * 0.5, 0)
	squish_axes = Vector2(0, 0.5)
	breathe = 0.0
	lean_amt = 0.0
	_raise = 1.0 if active else 0.0
	_flash = 0.0
	fade_after = -1.0
	dyn = mode == "checkpoint"
	set_mesh(Art.cached(["mark", mode, Art.sid(style), side, Tuning.quality], _build_mesh))
	while flags.size() < 2:
		flags.append(make_part())
	for i in 2:
		var f: Node2D = flags[i]
		f.visible = mode != "checkpoint"
		(f as Part).mesh = Art.cached(["pennant", mode, Art.sid(style), i], _pennant_builder(i))
		f.queue_redraw()
	(flags[0] as Node2D).position = Vector2(26.0, -STRIP_H * 0.5 - 92.0)
	(flags[1] as Node2D).position = Vector2(W - 26.0, -STRIP_H * 0.5 - 92.0)
	(flags[1] as Node2D).scale = Vector2(-1, 1)


func accent() -> Color:
	return Art.accent(style)


func _build_mesh(m: RefCounted) -> void:
	var dark := Art.is_dark(style)
	var acc := accent()
	match mode:
		"finish":
			var r := Rect2(-10.0, -STRIP_H * 0.5, W + 20.0, STRIP_H)
			if Tuning.quality >= 1:
				m.set_fx(2.2, 0.0, Art.gflags(style))
				m.glow_seg(Vector2(0, 0), Vector2(W, 0), 70.0, Art.a(acc.lightened(0.3), 0.45 if dark else 0.3), Art.a(acc, 0.0))
				m.reset_fx()
			m.rect(Rect2(r.position + Vector2(0, 6), r.size), Color(0, 0, 0, 0.18))
			var ink := Color(0.16, 0.06, 0.14) if not dark else Color(0.05, 0.03, 0.1)
			var n := int(ceil(r.size.x / CELL))
			for row in 2:
				for i in n:
					var c := Color.WHITE if (i + row) % 2 == 0 else ink
					m.rect(Rect2(Vector2(r.position.x + i * CELL, r.position.y + row * STRIP_H * 0.5), Vector2(CELL, STRIP_H * 0.5)), c)
			m.seg(Vector2(r.position.x, r.position.y), Vector2(r.end.x, r.position.y), acc.lightened(0.2), 5.0)
			m.seg(Vector2(r.position.x, r.end.y), Vector2(r.end.x, r.end.y), acc.darkened(0.2), 5.0)
			m.set_fx(0.0, 0.0, MK.FX_GLINT)
			m.rect(r, Color(1, 1, 1, 0.55))
			m.reset_fx()
			for x: float in [26.0, W - 26.0]:
				_post(m, x, acc)
		"checkpoint":
			var y := 0.0
			if Tuning.quality >= 1:
				m.set_fx(2.0, 0.0, Art.gflags(style))
				m.glow_seg(Vector2(0, y), Vector2(W, y), 36.0, Art.a(acc, 0.35 if dark else 0.22), Art.a(acc, 0.0))
				m.reset_fx()
			m.dashed(Vector2(8, y), Vector2(W - 8, y), Art.a(Color.WHITE, 0.85), 6.0, 26.0, 16.0, 0.0)
			m.dashed(Vector2(8, y + 3), Vector2(W - 8, y + 3), Art.a(acc.darkened(0.3), 0.5), 3.0, 26.0, 16.0, 0.0)
			var px := 34.0 if side == "left" else W - 34.0
			_post(m, px, acc)
		"arena":
			var r2 := Rect2(-10.0, -18.0, W + 20.0, 36.0)
			var hz := Art.hazard(style)
			var wc := Art.warning(style)
			if Tuning.quality >= 1:
				m.set_fx(3.0, 0.0, Art.gflags(style))
				m.glow_seg(Vector2(0, 0), Vector2(W, 0), 64.0, Art.a(hz, 0.45 if dark else 0.28), Art.a(hz, 0.0))
				m.reset_fx()
			m.rect(r2, Color(0.12, 0.04, 0.08, 0.92))
			var x := r2.position.x
			while x < r2.end.x:
				m.quad(Vector2(x, r2.end.y), Vector2(x + 22.0, r2.end.y), Vector2(x + 40.0, r2.position.y), Vector2(x + 18.0, r2.position.y), wc)
				x += 44.0
			m.seg(Vector2(r2.position.x, r2.position.y), Vector2(r2.end.x, r2.position.y), hz.lightened(0.3), 4.0)
			m.seg(Vector2(r2.position.x, r2.end.y), Vector2(r2.end.x, r2.end.y), hz.darkened(0.2), 4.0)
			for xx: float in [26.0, W - 26.0]:
				_post(m, xx, hz)


## Striped pole with a ball cap, standing on the line (local x).
func _post(m: RefCounted, x: float, col: Color) -> void:
	var top := -STRIP_H * 0.5 - 120.0
	var bottom := STRIP_H * 0.5 + 6.0
	m.seg(Vector2(x + 3, top + 6), Vector2(x + 3, bottom + 6), Color(0, 0, 0, 0.18), 12.0)
	var pole := Art.pill(Vector2(x, top), Vector2(x, bottom), 6.0, 6)
	m.convex(pole, Color.WHITE)
	var y := top + 6.0
	while y < bottom - 8.0:
		m.quad(Vector2(x - 6, y + 8), Vector2(x + 6, y), Vector2(x + 6, y + 8), Vector2(x - 6, y + 16), col)
		y += 18.0
	m.line(pole, col.darkened(0.45), 2.0, true)
	m.circle(Vector2(x, top - 4.0), 10.0, col.lightened(0.2), 14)
	m.circle(Vector2(x - 3.0, top - 7.0), 3.5, Color(1, 1, 1, 0.8), 8)


func _pennant_builder(i: int) -> Callable:
	return func(m: RefCounted) -> void:
		var c: Color = accent() if mode == "finish" else Art.hazard(style)
		if i == 1 and mode == "finish":
			c = Art.warning(style)
		var pts := PackedVector2Array([Vector2(6, 0), Vector2(84, 16), Vector2(6, 40)])
		m.convex(Art.shifted(pts, Vector2(0, 4)), Color(0, 0, 0, 0.18))
		m.gpoly(pts, PackedColorArray([c.lightened(0.25), c, c.darkened(0.2)]))
		m.line(pts, c.darkened(0.45), 2.0, true)
		if mode == "arena":
			m.circle(Vector2(30, 20), 8.0, Color(1, 1, 1, 0.92), 12)
			m.circle(Vector2(27, 19), 2.0, Color(0.1, 0.02, 0.05), 6)
			m.circle(Vector2(33, 19), 2.0, Color(0.1, 0.02, 0.05), 6)
		else:
			m.circle(Vector2(30, 20), 6.0, Color(1, 1, 1, 0.8), 10)


## Checkpoint: raise the flag (director calls this when the blob crosses the line).
func activate() -> void:
	if active:
		return
	active = true
	_flash = 1.0
	dyn = true


func _on_tick(dt: float) -> void:
	if fade_after >= 0.0:
		fade_after = maxf(0.0, fade_after - dt)
		if fade_after == 0.0:
			vis.modulate.a = move_toward(vis.modulate.a, 0.0, dt * 1.5)
	if mode == "checkpoint":
		_raise = move_toward(_raise, 1.0 if active else 0.0, dt * 1.6)
		_flash = maxf(0.0, _flash - dt * 1.4)


func _animate(_dt: float) -> void:
	vis_shift = Vector2.ZERO
	_apply_vis_transform()
	for i in flags.size():
		var f: Node2D = flags[i]
		if f.visible:
			f.skew = sin(t * 5.0 + float(i) * 1.3) * 0.12
			f.rotation = sin(t * 3.1 + float(i)) * 0.04 * (1.0 if i == 0 else -1.0)


func _paint_dyn(m: RefCounted) -> void:
	if mode != "checkpoint":
		return
	var px := 34.0 if side == "left" else W - 34.0
	var dir := 1.0 if side == "left" else -1.0
	var top := -STRIP_H * 0.5 - 110.0
	var y := lerpf(-6.0, top, ease(_raise, -1.6))
	var c: Color = accent() if active else Color(0.62, 0.6, 0.66)
	var wave := sin(t * 6.0) * 6.0
	var pts := PackedVector2Array([Vector2(px + dir * 6, y), Vector2(px + dir * 70, y + 14 + wave * 0.5),
		Vector2(px + dir * 82, y + 22 + wave), Vector2(px + dir * 6, y + 40)])
	m.convex(Art.shifted(pts, Vector2(0, 4)), Color(0, 0, 0, 0.16))
	m.convex(pts, c)
	m.line(pts, c.darkened(0.45), 2.0, true)
	m.circle(Vector2(px + dir * 34, y + 20), 7.0, Color(1, 1, 1, 0.85), 10)
	if _flash > 0.0:
		var k := _flash
		var cen := Vector2(px + dir * 40, y + 20)
		m.ring(cen, 20.0 + 90.0 * (1.0 - k), 30.0 + 110.0 * (1.0 - k), Art.a(c.lightened(0.4), 0.0), Art.a(c.lightened(0.4), 0.7 * k), 24)
		for i in 6:
			var ang := TAU * float(i) / 6.0 + t * 2.0
			m.sparkle(cen + Vector2(cos(ang), sin(ang)) * (40.0 + 60.0 * (1.0 - k)), 9.0 * k + 3.0, Art.a(Color.WHITE, k), ang)


func get_local_bounds() -> Rect2:
	return Rect2(0, -150.0, W, 190.0)
