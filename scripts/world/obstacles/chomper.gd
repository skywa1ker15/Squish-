extends "res://scripts/world/obstacles/obstacle_base.gd"
## Wall-mounted chomper: a toothy head on an extending neck that lunges across the lane and snaps.
## params: side ("left"|"right"), reach (lunge distance of the head centre), r (head radius), period, phase (0..1).
## Cycle: rest (chewing, eyes track the blob) -> WINDUP 0.55 s (pulls back, mouth wide, red eyes, dashed reach
## line + target mark) -> lunge 0.16 s -> hold 0.3 s -> retract 0.55 s. Hazard: head circle + neck capsule.
## Art: mount = vis mesh, neck = part stretched along x, head = cached mesh on a moving part,
## jaws/pupils/telegraph = fxp (one small buffer per frame).

const WIND := 0.55
const LUNGE := 0.16
const HOLD := 0.3
const BACK := 0.55
const MOUNT := 70.0

var side := "left"
var reach := 240.0
var r := 44.0
var period := 2.6
var phase := 0.0
var sx := 1.0
var x_rest := 0.0
var neck: Node2D
var head: Node2D
var _look := Vector2.RIGHT
var _mount_rect := Rect2()


func _build() -> void:
	display_name = "Chomper"
	hazard_kind = true
	side = params.get("side", "left")
	reach = params.get("reach", 240.0)
	r = params.get("r", 44.0)
	period = maxf(params.get("period", 2.6), WIND + LUNGE + HOLD + BACK + 0.4)
	phase = params.get("phase", 0.0)
	sx = 1.0 if side == "left" else -1.0
	var wall := 0.0 if side == "left" else W
	x_rest = wall + sx * (MOUNT + r * 0.8)
	height = maxf(r * 2.0 + 60.0, 150.0)
	_mount_rect = Rect2(-90.0, -60.0, 90.0 + MOUNT, 120.0) if side == "left" else Rect2(W - MOUNT, -60.0, MOUNT + 90.0, 120.0)
	pivot = Vector2(wall + sx * MOUNT * 0.5, 0)
	squish_axes = Vector2(0.5, 1)
	breathe = 0.01
	lean_amt = 0.0
	dyn = true
	_look = Vector2(sx, 0)
	var skin := Art.build_solid(Art.rrect(_mount_rect, 22.0), style, rseed)
	var m := Art.buf()
	Art.add_skin(m, skin)
	# hinge bolts
	for yy in [-34.0, 34.0]:
		var bp := Vector2(wall + sx * (MOUNT - 16.0), yy)
		m.circle(bp, 7.0, Art.solid_dark(style).darkened(0.3), 10)
		m.circle(bp + Vector2(-1.5, -1.5), 2.5, Color(1, 1, 1, 0.6), 6)
	set_mesh(m)
	if neck == null:
		neck = make_part()
		head = make_part()
	(neck as Part).mesh = Art.cached(["chomp_neck", Art.sid(style), Art.hazard(style)], _build_neck)
	(head as Part).mesh = Art.cached(["chomp_head", Art.sid(style), Art.hazard(style), Art.hazard_glow(style), r, Tuning.quality], _build_head)
	head.scale = Vector2(sx, 1)
	neck.queue_redraw()
	head.queue_redraw()
	_animate(0.0)


## Unit neck along +x (0..1), scaled by the part transform.
func _build_neck(m: RefCounted) -> void:
	var hz := Art.hazard(style)
	m.rect(Rect2(0.0, -15.0, 1.0, 30.0), hz.darkened(0.35))
	m.rect(Rect2(0.0, -9.0, 1.0, 18.0), hz.darkened(0.1))
	m.rect(Rect2(0.0, -9.0, 1.0, 4.0), hz.lightened(0.25))


## Head facing +x at origin (mirrored for right-side mounts).
func _build_head(m: RefCounted) -> void:
	var hz := Art.hazard(style)
	var hd := hz.darkened(0.35)
	var hl := hz.lightened(0.35)
	if Tuning.quality >= 1:
		m.set_fx(3.0, 0.0, Art.gflags(style))
		m.fan(Vector2.ZERO, r * 1.8, Art.a(Art.hglow(style), 0.4), Art.a(Art.hglow(style), 0.0), 20)
		m.reset_fx()
	# back spikes
	for i in 5:
		var ang := PI * 0.55 + PI * 0.9 * float(i) / 4.0
		var d := Vector2.from_angle(ang)
		var o := d.orthogonal()
		m.tri3(d * r * 0.8 + o * 8.0, d * r * 1.32, d * r * 0.8 - o * 8.0, hl, hl.lightened(0.3), hd)
	var body := Art.circle_pts(Vector2.ZERO, r, 26)
	m.convex(Art.shifted(body, Vector2(0, 5)), Color(0, 0, 0, 0.2))
	m.gpoly(body, Art.lgrad(body, hl, hd))
	m.line(body, hz.darkened(0.6), 2.2, true)
	# cheek gloss
	m.convex(Art.ellipse_pts(Vector2(-r * 0.32, -r * 0.42), r * 0.26, r * 0.12, -0.5, 12), Color(1, 1, 1, 0.45))
	# eye whites (pupils are painted per frame)
	for e in _eye_pos():
		var ep: Vector2 = e
		m.circle(ep + Vector2(0, 2), r * 0.27, Color(0, 0, 0, 0.25), 12)
		m.circle(ep, r * 0.25, Color(1, 1, 1), 14)
	# nostrils
	m.circle(Vector2(r * 0.78, -r * 0.18), 2.5, hz.darkened(0.6), 6)


func _eye_pos() -> Array:
	return [Vector2(r * 0.05, -r * 0.55), Vector2(r * 0.42, -r * 0.5)]


## [ext 0..1 (negative = pulled back), state, f]: state 0 rest, 1 windup, 2 lunge, 3 hold, 4 retract.
func state_at(time: float) -> Array:
	var u := fposmod(time + phase * period, period)
	var rest := period - (WIND + LUNGE + HOLD + BACK)
	if u < rest:
		return [0.0, 0, u / rest]
	u -= rest
	if u < WIND:
		var f := u / WIND
		return [-0.08 * smoothstep(0.0, 1.0, f), 1, f]
	u -= WIND
	if u < LUNGE:
		var f2 := u / LUNGE
		return [1.0 - (1.0 - f2) * (1.0 - f2), 2, f2]
	u -= LUNGE
	if u < HOLD:
		return [1.0, 3, u / HOLD]
	u -= HOLD
	var f3 := u / BACK
	return [1.0 - smoothstep(0.0, 1.0, f3), 4, f3]


func head_x(time: float) -> float:
	return x_rest + sx * reach * float(state_at(time)[0])


func mouth_at(time: float) -> float:
	var st := state_at(time)
	match int(st[1]):
		0:
			return 0.12 + 0.1 * sin(time * 7.0)
		1:
			return float(st[2])
		2:
			return 1.0 - float(st[2])
		3:
			return 0.0
	return 0.2 * float(st[2])


func observe_blobs(blobs: Array) -> void:
	super.observe_blobs(blobs)
	var hc := g(Vector2(head_x(t), 0))
	var best := INF
	for b in blobs:
		if b == null or not is_instance_valid(b) or b.dead:
			continue
		var d: Vector2 = (b.center as Vector2) - hc
		if d.length() < best:
			best = d.length()
			_look = d / maxf(1.0, d.length())


func _animate(_dt: float) -> void:
	var st := state_at(t)
	var hx := head_x(t)
	var shake := 0.0
	if int(st[1]) == 1:
		shake = sin(t * 60.0) * 2.0 * float(st[2])
	head.position = Vector2(hx, shake)
	var wall_face := (0.0 if side == "left" else W) + sx * (MOUNT - 6.0)
	neck.position = Vector2(wall_face, 0)
	neck.scale = Vector2(maxf(1.0, (hx - wall_face) * sx), 1.0) * Vector2(sx, 1.0)


func _paint_dyn(m: RefCounted) -> void:
	var st := state_at(t)
	var s: int = st[1]
	var hx := head_x(t)
	var hc := Vector2(hx, 0)
	var hz := Art.hazard(style)
	# telegraph: reach line + target mark
	if s == 1:
		var k := 0.6 + 0.4 * sin(t * 26.0)
		var tip := Vector2(x_rest + sx * (reach + r), 0)
		Art.warn_dash(m, Vector2(hx + sx * r, 0), tip, style, t, k, 4.0)
		m.arc(tip - Vector2(sx * r, 0), r, 0.0, TAU, Art.a(Art.warning(style), 0.6 * k), 3.0, 20)
		Art.warn_icon(m, Vector2(x_rest, -r - 34.0), 16.0, style, k)
	# jaws (open by angle) — upper and lower wedge with teeth, facing sx
	var open := mouth_at(t) * 0.75
	var dk := Color(0.16, 0.04, 0.08, 0.95)
	var mouth_c := hc + Vector2(sx * r * 0.25, r * 0.1)
	if open > 0.05:
		var in_pts := PackedVector2Array([mouth_c, mouth_c + Vector2(sx * r * 0.95, 0).rotated(-sx * open), mouth_c + Vector2(sx * r * 0.95, 0).rotated(sx * open)])
		m.convex(in_pts, dk)
	for jaw: float in [-1.0, 1.0]:
		var ang := jaw * open
		var dir := Vector2(sx, 0).rotated(ang * sx)
		var nrm := Vector2(-dir.y, dir.x) * jaw * sx
		var base := mouth_c
		var tip := base + dir * r * 0.95
		var back := base + nrm * r * 0.32
		var jp := PackedVector2Array([base, tip, tip + nrm * r * 0.16 - dir * 6.0, back + dir * r * 0.3, back])
		m.gpoly(jp, PackedColorArray([hz, hz.lightened(0.3), hz.darkened(0.2), hz.darkened(0.3), hz.darkened(0.35)]))
		m.line(jp, hz.darkened(0.6), 1.8, true)
		# teeth along the inner edge
		for i in 3:
			var f := 0.3 + 0.22 * float(i)
			var q := base.lerp(tip, f) + nrm * 1.0
			m.tri(q - dir * 4.5, q + dir * 4.5, q - nrm * 9.0 + dir * 0.5, Color(1, 1, 0.96))
	# pupils (red & squinting during the windup)
	var angry := s == 1 or s == 2
	for e in _eye_pos():
		var ep := hc + Vector2((e as Vector2).x * sx, (e as Vector2).y)
		var iris := hz.darkened(0.55) if not angry else Color(0.9, 0.05, 0.08)
		Art.eye(m, ep, r * 0.25, _look, 0.55 if angry else 0.0, iris)


func _debris_points() -> PackedVector2Array:
	var hx := head_x(t)
	var pts := PackedVector2Array()
	for i in 6:
		pts.append(Vector2(hx, 0) + Vector2.from_angle(TAU * float(i) / 6.0) * r * 0.8)
	return pts


func _on_register(cw: CollisionWorld) -> void:
	add_box_solid(cw, _mount_rect, 22.0 * 0.6)
	var hx := head_x(t)
	var hc := g(Vector2(hx, 0))
	cw.add_hazard(Geo.circle(hc, r * 0.9), self)
	var wall_face := (0.0 if side == "left" else W) + sx * MOUNT
	if (hx - sx * r * 0.5 - wall_face) * sx > 2.0:
		cw.add_hazard(Geo.capsule(g(Vector2(wall_face, 0)), g(Vector2(hx - sx * r * 0.5, 0)), 13.0), self)
