extends "res://scripts/world/obstacles/obstacle_base.gd"
## Rotating hazard ring with one gap (timing): slip in through the gap for the reward inside, or go around.
## params: cx, R (ring centre-line radius), th (ring thickness), gap (gap angle, radians), speed (rad/s), phase.
## Art: the ring is ONE cached mesh on a rotating part; the inner reward glow is the static vis mesh.

var cx := 360.0
var R := 150.0
var th := 20.0
var gap := 1.4
var speed := 0.8
var phase := 0.0
var ring_part: Node2D


func _build() -> void:
	display_name = "Ring Gate"
	hazard_kind = true
	cx = params.get("cx", W * 0.5)
	R = params.get("R", 150.0)
	th = params.get("th", 20.0)
	gap = params.get("gap", 1.4)
	speed = params.get("speed", 0.8)
	phase = params.get("phase", 0.0)
	height = (R + th) * 2.0 + 30.0
	pivot = Vector2(cx, 0)
	squish_axes = Vector2(1, 1)
	breathe = 0.008
	lean_amt = 0.0
	if ring_part == null:
		ring_part = make_part()
	(ring_part as Part).mesh = Art.cached(["ring", Art.sid(style), Art.hazard(style), Art.warning(style), R, th, gap, Tuning.quality], _build_ring)
	ring_part.position = Vector2(cx, 0)
	ring_part.queue_redraw()
	var acc := Art.accent(style)
	var m := Art.buf()
	m.set_fx(1.6, 0.0, Art.gflags(style))
	m.fan(Vector2(cx, 0), R - th, Art.a(acc, 0.22), Art.a(acc, 0.04), 28)
	m.reset_fx()
	# faint orbit guide
	var segs := 36
	for i in segs:
		if i % 3 == 0:
			var a0 := TAU * float(i) / float(segs)
			m.arc(Vector2(cx, 0), R + th + 14.0, a0, a0 + TAU / float(segs), Art.a(acc, 0.35), 2.0, 2)
	set_mesh(m)
	_animate(0.0)


func _build_ring(m: RefCounted) -> void:
	var hz := Art.hazard(style)
	var hl := hz.lightened(0.4)
	var hd := hz.darkened(0.3)
	var wc := Art.warning(style)
	var a0 := gap * 0.5
	var a1 := TAU - gap * 0.5
	var n := int(ceil((a1 - a0) / 0.12))
	if Tuning.quality >= 1:
		m.set_fx(4.0, 0.0, Art.gflags(style))
		for i in n:
			var aa := lerpf(a0, a1, float(i) / float(n))
			var ab := lerpf(a0, a1, float(i + 1) / float(n))
			m.glow_seg(Vector2.from_angle(aa) * R, Vector2.from_angle(ab) * R, th * 1.9, Art.a(Art.hglow(style), 0.35), Art.a(Art.hglow(style), 0.0), 2)
		m.reset_fx()
	# outer / inner spikes
	var ns := int((a1 - a0) * R / 26.0)
	for i in ns:
		var aa := lerpf(a0 + 0.08, a1 - 0.08, (float(i) + 0.5) / float(ns))
		var d := Vector2.from_angle(aa)
		var o := d.orthogonal()
		for sg: float in [1.0, -1.0]:
			var b := d * (R + sg * th * 0.45)
			m.tri3(b + o * 6.0, b + d * sg * 11.0, b - o * 6.0, hl, hl.lightened(0.3), hd)
	# band (gradient across the thickness)
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	for i in n + 1:
		var aa := lerpf(a0, a1, float(i) / float(n))
		outer.append(Vector2.from_angle(aa) * (R + th * 0.5))
		inner.append(Vector2.from_angle(aa) * (R - th * 0.5))
	for i in n:
		var cA := hd if i % 2 == 0 else hz
		m.quad(outer[i], outer[i + 1], inner[i + 1], inner[i], cA)
		var mid0 := (outer[i] + inner[i]) * 0.5
		var mid1 := (outer[i + 1] + inner[i + 1]) * 0.5
		m.quad(outer[i], outer[i + 1], mid1.lerp(outer[i + 1], 0.4), mid0.lerp(outer[i], 0.4), Art.a(hl, 0.55))
	m.line(outer, hz.darkened(0.6), 2.0)
	m.line(inner, hz.darkened(0.6), 2.0)
	# glowing caps at the gap edges (where you slip in)
	for aa in [a0, a1]:
		var c := Vector2.from_angle(aa) * R
		m.circle(c, th * 0.62, hz.darkened(0.4), 14)
		m.circle(c, th * 0.48, wc, 14)
		m.set_fx(6.0, 0.0, 0)
		m.circle(c, th * 0.3, Color(1, 1, 1, 0.95), 10)
		m.reset_fx()


func angle_at(time: float) -> float:
	return phase + speed * time


func _animate(_dt: float) -> void:
	ring_part.rotation = angle_at(t)


## Gap direction (local unit vector) at time.
func gap_dir(time: float) -> Vector2:
	return Vector2.from_angle(angle_at(time))


func _debris_points() -> PackedVector2Array:
	var pts := PackedVector2Array()
	var ang := angle_at(t)
	for i in 8:
		pts.append(Vector2(cx, 0) + Vector2.from_angle(ang + gap * 0.5 + (TAU - gap) * (float(i) + 0.5) / 8.0) * R)
	return pts


func _on_register(cw: CollisionWorld) -> void:
	var ang := angle_at(t)
	var c := Vector2(cx, 0)
	var a0 := ang + gap * 0.5
	var a1 := ang + TAU - gap * 0.5
	# chord sag at 0.38 rad steps is R * (1 - cos 0.19) ~= 2.7 px: covered by the capsule radius
	var n := int(ceil((a1 - a0) / 0.38))
	var xf := get_global_transform()
	var prev := xf * (c + Vector2.from_angle(a0) * R)
	for i in n:
		var nxt := xf * (c + Vector2.from_angle(lerpf(a0, a1, float(i + 1) / float(n))) * R)
		cw.add_hazard(Geo.capsule(prev, nxt, th * 0.5), self)
		prev = nxt
