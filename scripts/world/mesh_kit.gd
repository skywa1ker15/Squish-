extends RefCounted
## Batched triangle-mesh builder for world art (owner: world agent).
## In gl_compatibility every draw_polygon / draw_polyline / draw_circle is its own draw call, so obstacle art is
## accumulated into ONE indexed triangle array (points + colours + uv) and submitted with a single
## canvas_item_add_triangle_array. Per-vertex UV carries cheap shader effects (see world_art.gdshader):
##   uv.x = pulse speed (rad/s, 0 = static), uv.y = phase + 8 * flags (FX_ADD additive, FX_GLINT sweeping glint).
## Buffers are reused (clear() keeps nothing allocated per frame beyond PackedArray growth).

const FX_ADD := 1
const FX_GLINT := 2
const FEATHER := 1.1

var p := PackedVector2Array()
var c := PackedColorArray()
var uv := PackedVector2Array()
var idx := PackedInt32Array()
var fx := Vector2.ZERO          ## uv applied to vertices appended from now on
var base_flags := 0             ## flags OR-ed into every set_fx() (e.g. FX_ADD for a dark-theme glow layer)
var xf := Transform2D.IDENTITY  ## optional transform applied to appended vertices (use_xf)
var use_xf := false


func clear() -> void:
	p.resize(0)
	c.resize(0)
	uv.resize(0)
	idx.resize(0)
	reset_fx()


func is_empty() -> bool:
	return idx.is_empty()


func vcount() -> int:
	return p.size()


## Effect state for subsequent primitives. pulse: alpha pulse speed (0 = none); flags: FX_ADD | FX_GLINT.
func set_fx(pulse: float = 0.0, phase: float = 0.0, flags: int = 0) -> void:
	fx = Vector2(pulse, fposmod(phase, TAU) + 8.0 * float(flags | base_flags))


func reset_fx() -> void:
	fx = Vector2(0.0, 8.0 * float(base_flags))


func set_base_flags(f: int) -> void:
	base_flags = f
	reset_fx()


func set_xf(t: Transform2D) -> void:
	xf = t
	use_xf = t != Transform2D.IDENTITY


func clear_xf() -> void:
	xf = Transform2D.IDENTITY
	use_xf = false


func _v(q: Vector2, col: Color) -> void:
	p.append(xf * q if use_xf else q)
	c.append(col)
	uv.append(fx)


func _t(a: int, b: int, d: int) -> void:
	idx.append(a)
	idx.append(b)
	idx.append(d)


# ---------------------------------------------------------------------------------------------------------------
# Fills
# ---------------------------------------------------------------------------------------------------------------

## Any simple polygon (triangulated; falls back to a fan for degenerate input).
func poly(pts: PackedVector2Array, col: Color) -> void:
	var n := pts.size()
	if n < 3 or col.a <= 0.003:
		return
	var tri := Geometry2D.triangulate_polygon(pts)
	var base := p.size()
	for q in pts:
		_v(q, col)
	if tri.is_empty():
		for i in range(1, n - 1):
			_t(base, base + i, base + i + 1)
	else:
		for i in tri:
			idx.append(base + i)


## Polygon with per-vertex colours.
func gpoly(pts: PackedVector2Array, cols: PackedColorArray) -> void:
	var n := pts.size()
	if n < 3:
		return
	var tri := Geometry2D.triangulate_polygon(pts)
	var base := p.size()
	for i in n:
		_v(pts[i], cols[i] if i < cols.size() else cols[cols.size() - 1])
	if tri.is_empty():
		for i in range(1, n - 1):
			_t(base, base + i, base + i + 1)
	else:
		for i in tri:
			idx.append(base + i)


## Convex polygon (fan from vertex 0) — cheap, for per-frame shapes.
func convex(pts: PackedVector2Array, col: Color) -> void:
	var n := pts.size()
	if n < 3 or col.a <= 0.003:
		return
	var base := p.size()
	for q in pts:
		_v(q, col)
	for i in range(1, n - 1):
		_t(base, base + i, base + i + 1)


func tri(a: Vector2, b: Vector2, d: Vector2, col: Color) -> void:
	if col.a <= 0.003:
		return
	var base := p.size()
	_v(a, col)
	_v(b, col)
	_v(d, col)
	_t(base, base + 1, base + 2)


func tri3(a: Vector2, b: Vector2, d: Vector2, ca: Color, cb: Color, cd: Color) -> void:
	var base := p.size()
	_v(a, ca)
	_v(b, cb)
	_v(d, cd)
	_t(base, base + 1, base + 2)


func quad(a: Vector2, b: Vector2, d: Vector2, e: Vector2, col: Color) -> void:
	if col.a <= 0.003:
		return
	var base := p.size()
	_v(a, col)
	_v(b, col)
	_v(d, col)
	_v(e, col)
	_t(base, base + 1, base + 2)
	_t(base, base + 2, base + 3)


func rect(r: Rect2, col: Color) -> void:
	quad(r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y), col)


## Anti-aliased disc (n segments + 1 px feather ring).
func circle(cen: Vector2, r: float, col: Color, n: int = 18) -> void:
	if r <= 0.2 or col.a <= 0.003:
		return
	var base := p.size()
	_v(cen, col)
	var ca := Color(col.r, col.g, col.b, 0.0)
	var ri := maxf(0.0, r - FEATHER * 0.5)
	var ro := r + FEATHER * 0.5
	for i in n:
		var ang := TAU * float(i) / float(n)
		var d := Vector2(cos(ang), sin(ang))
		_v(cen + d * ri, col)
		_v(cen + d * ro, ca)
	for i in n:
		var j := (i + 1) % n
		var a0 := base + 1 + i * 2
		var a1 := base + 1 + j * 2
		_t(base, a0, a1)
		_t(a0, a0 + 1, a1 + 1)
		_t(a0, a1 + 1, a1)


## Radial gradient disc.
func fan(cen: Vector2, r: float, c_in: Color, c_out: Color, n: int = 20) -> void:
	if r <= 0.5 or (c_in.a <= 0.003 and c_out.a <= 0.003):
		return
	var base := p.size()
	_v(cen, c_in)
	for i in n:
		var ang := TAU * float(i) / float(n)
		_v(cen + Vector2(cos(ang), sin(ang)) * r, c_out)
	for i in n:
		_t(base, base + 1 + i, base + 1 + (i + 1) % n)


## Gradient annulus r0..r1.
func ring(cen: Vector2, r0: float, r1: float, c0: Color, c1: Color, n: int = 28) -> void:
	if c0.a <= 0.003 and c1.a <= 0.003:
		return
	var base := p.size()
	for i in n:
		var ang := TAU * float(i) / float(n)
		var d := Vector2(cos(ang), sin(ang))
		_v(cen + d * r0, c0)
		_v(cen + d * r1, c1)
	for i in n:
		var j := (i + 1) % n
		_t(base + i * 2, base + i * 2 + 1, base + j * 2)
		_t(base + j * 2, base + i * 2 + 1, base + j * 2 + 1)


## Anti-aliased arc stroke (a0..a1, radians) of width w.
func arc(cen: Vector2, r: float, a0: float, a1: float, col: Color, w: float, n: int = 12) -> void:
	if col.a <= 0.003 or n < 1:
		return
	var pts := PackedVector2Array()
	pts.resize(n + 1)
	for i in n + 1:
		var ang := lerpf(a0, a1, float(i) / float(n))
		pts[i] = cen + Vector2(cos(ang), sin(ang)) * r
	line(pts, col, w)


# ---------------------------------------------------------------------------------------------------------------
# Strokes
# ---------------------------------------------------------------------------------------------------------------

## Anti-aliased polyline (mitred joins, 1 px alpha feather). closed: joins last point to first.
func line(pts: PackedVector2Array, col: Color, w: float, closed: bool = false) -> void:
	if col.a <= 0.003:
		return
	_stroke(pts, PackedColorArray(), col, w, closed)


## Polyline with per-vertex colours.
func cline(pts: PackedVector2Array, cols: PackedColorArray, w: float, closed: bool = false) -> void:
	_stroke(pts, cols, Color.WHITE, w, closed)


func seg(a: Vector2, b: Vector2, col: Color, w: float) -> void:
	if col.a <= 0.003:
		return
	var d := b - a
	var L := d.length()
	if L < 0.01:
		return
	var nrm := Vector2(-d.y, d.x) / L
	var hw := w * 0.5
	var ho := hw + FEATHER
	var ca := Color(col.r, col.g, col.b, 0.0)
	var base := p.size()
	_v(a + nrm * ho, ca)
	_v(a + nrm * hw, col)
	_v(a - nrm * hw, col)
	_v(a - nrm * ho, ca)
	_v(b + nrm * ho, ca)
	_v(b + nrm * hw, col)
	_v(b - nrm * hw, col)
	_v(b - nrm * ho, ca)
	for k in 3:
		_t(base + k, base + k + 1, base + 4 + k)
		_t(base + k + 1, base + 5 + k, base + 4 + k)


func _stroke(pts: PackedVector2Array, cols: PackedColorArray, col: Color, w: float, closed: bool) -> void:
	var n := pts.size()
	if n < 2:
		return
	if closed and n >= 3 and pts[0].distance_squared_to(pts[n - 1]) < 0.01:
		n -= 1
	var per := cols.size() >= n
	var hw := w * 0.5
	var ho := hw + FEATHER
	var base := p.size()
	for i in n:
		var q := pts[i]
		var prev: Vector2
		var nxt: Vector2
		if closed:
			prev = pts[(i - 1 + n) % n]
			nxt = pts[(i + 1) % n]
		else:
			prev = pts[maxi(i - 1, 0)]
			nxt = pts[mini(i + 1, n - 1)]
		var d0 := q - prev
		var d1 := nxt - q
		if d0.length_squared() < 0.0001:
			d0 = d1
		if d1.length_squared() < 0.0001:
			d1 = d0
		var n0 := Vector2(-d0.y, d0.x).normalized()
		var n1 := Vector2(-d1.y, d1.x).normalized()
		var m := n0 + n1
		var ml := m.length()
		if ml < 0.001:
			m = n1
		else:
			m /= ml
		var sc := 1.0 / maxf(0.35, m.dot(n1))
		var cc := cols[i] if per else col
		var ca := Color(cc.r, cc.g, cc.b, 0.0)
		_v(q + m * ho * sc, ca)
		_v(q + m * hw * sc, cc)
		_v(q - m * hw * sc, cc)
		_v(q - m * ho * sc, ca)
	var segs := n if closed else n - 1
	for i in segs:
		var a0 := base + i * 4
		var a1 := base + ((i + 1) % n) * 4
		for k in 3:
			_t(a0 + k, a0 + k + 1, a1 + k)
			_t(a0 + k + 1, a1 + k + 1, a1 + k)


## Soft glow capsule along a segment (c_in on the axis fading to c_out at distance r).
func glow_seg(a: Vector2, b: Vector2, r: float, c_in: Color, c_out: Color, ends: int = 6) -> void:
	if c_in.a <= 0.003 and c_out.a <= 0.003:
		return
	var d := b - a
	if d.length_squared() < 0.01:
		fan(a, r, c_in, c_out, 16)
		return
	var u := d.normalized()
	var nrm := u.orthogonal() * r
	var base := p.size()
	_v(a + nrm, c_out)
	_v(a, c_in)
	_v(a - nrm, c_out)
	_v(b + nrm, c_out)
	_v(b, c_in)
	_v(b - nrm, c_out)
	_t(base, base + 1, base + 3)
	_t(base + 1, base + 4, base + 3)
	_t(base + 1, base + 2, base + 4)
	_t(base + 2, base + 5, base + 4)
	_half(a, -u, r, c_in, c_out, ends)
	_half(b, u, r, c_in, c_out, ends)


func _half(cen: Vector2, dir: Vector2, r: float, c_in: Color, c_out: Color, n: int) -> void:
	var base := p.size()
	_v(cen, c_in)
	var a0 := dir.angle() - PI * 0.5
	for i in n + 1:
		var ang := a0 + PI * float(i) / float(n)
		_v(cen + Vector2(cos(ang), sin(ang)) * r, c_out)
	for i in n:
		_t(base, base + 1 + i, base + 2 + i)


## Dashed segment (phase in px, marching).
func dashed(a: Vector2, b: Vector2, col: Color, w: float, dash: float, gap: float, phase: float) -> void:
	var d := b - a
	var L := d.length()
	if L < 1.0 or col.a <= 0.003:
		return
	var u := d / L
	var period := dash + gap
	var s := -fposmod(phase, period)
	while s < L:
		var s0 := maxf(0.0, s)
		var s1 := minf(L, s + dash)
		if s1 > s0 + 0.5:
			seg(a + u * s0, a + u * s1, col, w)
		s += period


## Open chevron (">" pointing along dir).
func chevron(cen: Vector2, dir: Vector2, s: float, col: Color, w: float = 5.0) -> void:
	var n := dir.normalized()
	var o := n.orthogonal()
	line(PackedVector2Array([cen - n * s * 0.5 + o * s * 0.7, cen + n * s * 0.5, cen - n * s * 0.5 - o * s * 0.7]), col, w)


## 4-point twinkle star.
func sparkle(cen: Vector2, s: float, col: Color, rot: float = 0.0) -> void:
	if s <= 0.3 or col.a <= 0.003:
		return
	var base := p.size()
	_v(cen, col)
	for i in 8:
		var ang := rot + TAU * float(i) / 8.0
		var r := s if i % 2 == 0 else s * 0.24
		_v(cen + Vector2(cos(ang), sin(ang)) * r, col)
	for i in 8:
		_t(base, base + 1 + i, base + 1 + (i + 1) % 8)


# ---------------------------------------------------------------------------------------------------------------
# Composition / submission
# ---------------------------------------------------------------------------------------------------------------

## Append another buffer (optionally transformed / alpha-scaled). Build-time helper (loops over indices).
func append(o: RefCounted, xf: Transform2D = Transform2D.IDENTITY, alpha: float = 1.0) -> void:
	if o == null or o.idx.is_empty():
		return
	var base := p.size()
	if xf == Transform2D.IDENTITY:
		p.append_array(o.p)
	else:
		p.append_array(xf * (o.p as PackedVector2Array))
	if alpha >= 0.999:
		c.append_array(o.c)
	else:
		var cs: PackedColorArray = (o.c as PackedColorArray).duplicate()
		for i in cs.size():
			cs[i].a *= alpha
		c.append_array(cs)
	uv.append_array(o.uv)
	if base == 0:
		idx.append_array(o.idx)
	else:
		var src: PackedInt32Array = o.idx
		var start := idx.size()
		idx.resize(start + src.size())
		for i in src.size():
			idx[start + i] = src[i] + base


## Re-tag every vertex with an effect (e.g. make a whole glow layer additive).
func tag_all(pulse: float, phase: float, flags: int) -> void:
	var v := Vector2(pulse, fposmod(phase, TAU) + 8.0 * float(flags))
	uv.fill(v)


func draw(ci: CanvasItem) -> void:
	if idx.is_empty():
		return
	RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), idx, p, c, uv)


func draw_rid(rid: RID) -> void:
	if idx.is_empty():
		return
	RenderingServer.canvas_item_add_triangle_array(rid, idx, p, c, uv)
