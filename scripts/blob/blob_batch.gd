extends RefCounted
## Allocation-free triangle batcher. Every shape (fills, anti-aliased strokes, atlas sprites) is appended to ONE
## indexed triangle array that is submitted with a single canvas_item_add_triangle_array() call using the shared
## sprite atlas (blob_art.gd) -> one draw call per system instead of one per primitive / texture switch.
## Output coordinates are the canvas item's local space. The d_* helpers build polygons in a "design" space that
## is mapped to output space with `xf` (the face draws in a 46 px-radius design frame).
## Buffers are persistent; a fixed prefix (base_v / base_i) can be owned by the caller (constant topology).

const Art := preload("res://scripts/blob/blob_art.gd")

var pts := PackedVector2Array()
var cols := PackedColorArray()
var uvs := PackedVector2Array()
var idx := PackedInt32Array()
var nv := 0
var ni := 0
var base_v := 0                 ## caller-owned vertex prefix (kept across frames)
var base_i := 0                 ## caller-owned index prefix
var uv_off := Vector2.ZERO      ## added to atlas UVs (the jelly shader uses +2 to flag "atlas" vertices)
var white := Vector2.ZERO       ## UV of an opaque white texel (+ uv_off) for untextured fills
var aa := 1.0                   ## anti-alias fringe width in output units
var xf := Transform2D.IDENTITY  ## design -> output transform used by commit() / d_sprite()
var tex_rid := RID()

var _uv0 := PackedVector2Array()   # per atlas kind: uv rect position (+uv_off)
var _uv1 := PackedVector2Array()   # per atlas kind: uv rect end (+uv_off)

# scratch polygons: design space (_d) and output space (sp)
var _d := PackedVector2Array()
var _dn := 0
var _c := PackedVector2Array()
var sp := PackedVector2Array()
var sn := 0


func _init(p_uv_off: Vector2 = Vector2.ZERO) -> void:
	uv_off = p_uv_off
	tex_rid = Art.atlas().get_rid()
	var k := Art.ATLAS_KINDS.size()
	_uv0.resize(k)
	_uv1.resize(k)
	for i in k:
		var r := Art.atlas_uv(i)
		_uv0[i] = r.position + uv_off
		_uv1[i] = r.end + uv_off
	white = Art.atlas_white() + uv_off
	_d.resize(96)
	_c.resize(96)
	sp.resize(96)


func begin() -> void:
	nv = base_v
	ni = base_i


static func _po2(n: int) -> int:
	var p := 64
	while p < n:
		p <<= 1
	return p


## Make room for v more vertices and i more indices. Sizes are powers of two so the resize back to the exact
## count in flush() stays inside the same allocation bucket (no realloc in steady state).
func need(v: int, i: int) -> void:
	if nv + v > pts.size():
		var n := _po2(nv + v)
		pts.resize(n)
		cols.resize(n)
		uvs.resize(n)
	if ni + i > idx.size():
		idx.resize(_po2(ni + i))


## Submit everything as one triangle array (one draw call).
func flush(ci: RID) -> void:
	if ni <= 0 or nv <= 0:
		return
	if pts.size() != nv:
		pts.resize(nv)
		cols.resize(nv)
		uvs.resize(nv)
	if idx.size() != ni:
		idx.resize(ni)
	RenderingServer.canvas_item_add_triangle_array(ci, idx, pts, cols, uvs, PackedInt32Array(), PackedFloat32Array(), tex_rid)


func vertex_count() -> int:
	return nv


# ---------------------------------------------------------------- sprites

## Atlas sprite centred at c (output space) with half-extent axes hx / hy.
func sprite(kind: int, c: Vector2, hx: Vector2, hy: Vector2, col: Color) -> void:
	need(4, 6)
	var v := nv
	var a := _uv0[kind]
	var b := _uv1[kind]
	pts[v] = c - hx - hy
	pts[v + 1] = c + hx - hy
	pts[v + 2] = c + hx + hy
	pts[v + 3] = c - hx + hy
	uvs[v] = a
	uvs[v + 1] = Vector2(b.x, a.y)
	uvs[v + 2] = b
	uvs[v + 3] = Vector2(a.x, b.y)
	cols[v] = col
	cols[v + 1] = col
	cols[v + 2] = col
	cols[v + 3] = col
	var w := ni
	idx[w] = v
	idx[w + 1] = v + 1
	idx[w + 2] = v + 2
	idx[w + 3] = v
	idx[w + 4] = v + 2
	idx[w + 5] = v + 3
	nv += 4
	ni += 6


## Axis-aligned atlas sprite (output space), size = full width / height.
func sprite_at(kind: int, c: Vector2, size: Vector2, col: Color) -> void:
	sprite(kind, c, Vector2(size.x * 0.5, 0.0), Vector2(0.0, size.y * 0.5), col)


## Atlas sprite in design space (mapped through xf), optional rotation.
func d_sprite(kind: int, p: Vector2, size: Vector2, col: Color, rot: float = 0.0) -> void:
	var hx := Vector2(size.x * 0.5, 0.0)
	var hy := Vector2(0.0, size.y * 0.5)
	if rot != 0.0:
		hx = hx.rotated(rot)
		hy = hy.rotated(rot)
	sprite(kind, xf * p, xf.basis_xform(hx), xf.basis_xform(hy), col)


## Untextured solid quad (output space corners).
func quad(a: Vector2, b: Vector2, c: Vector2, d: Vector2, col: Color) -> void:
	need(4, 6)
	var v := nv
	pts[v] = a
	pts[v + 1] = b
	pts[v + 2] = c
	pts[v + 3] = d
	for k in 4:
		uvs[v + k] = white
		cols[v + k] = col
	var w := ni
	idx[w] = v
	idx[w + 1] = v + 1
	idx[w + 2] = v + 2
	idx[w + 3] = v
	idx[w + 4] = v + 2
	idx[w + 5] = v + 3
	nv += 4
	ni += 6


# ---------------------------------------------------------------- scratch polygon (design space)

func d_clear() -> void:
	_dn = 0


func d_add(p: Vector2) -> void:
	if _dn >= _d.size():
		_d.resize(_dn * 2)
	_d[_dn] = p
	_dn += 1


func d_count() -> int:
	return _dn


func d_get(i: int) -> Vector2:
	return _d[i]


func d_set(i: int, p: Vector2) -> void:
	_d[i] = p


## Appends an ellipse (clockwise on screen, starting at angle a0).
func d_ellipse(c: Vector2, rx: float, ry: float, segs: int, a0: float = 0.0) -> void:
	if _dn + segs > _d.size():
		_d.resize(_dn + segs + 32)
	var da := TAU / float(segs)
	var cs := cos(da)
	var sn_ := sin(da)
	var x := cos(a0)
	var y := sin(a0)
	for i in segs:
		_d[_dn] = Vector2(c.x + x * rx, c.y + y * ry)
		_dn += 1
		var nx := x * cs - y * sn_
		y = x * sn_ + y * cs
		x = nx
	return


## Appends a quadratic curve a -> b (segs + 1 points; skip_first drops the first point).
func d_quad(a: Vector2, ctrl: Vector2, b: Vector2, segs: int, skip_first: bool = false) -> void:
	var inv := 1.0 / float(segs)
	for i in range(1 if skip_first else 0, segs + 1):
		var t := float(i) * inv
		var u := 1.0 - t
		d_add(a * (u * u) + ctrl * (2.0 * u * t) + b * (t * t))


## Clips the design polygon to y >= top + slope * (x - cx) and y <= bot (use -INF / INF to disable).
func d_clip(cx: float, top: float, slope: float, bot: float) -> void:
	if top > -INF:
		_clip_half(Vector2(cx, top), Vector2(-slope, 1.0))
	if bot < INF:
		_clip_half(Vector2(cx, bot), Vector2(0.0, -1.0))


func _clip_half(a: Vector2, n: Vector2) -> void:
	var m := _dn
	if m < 3:
		_dn = 0
		return
	if _c.size() < m * 2:
		_c.resize(m * 2)
	var o := 0
	var p := _d[m - 1]
	var dp := (p - a).dot(n)
	for i in m:
		var q := _d[i]
		var dq := (q - a).dot(n)
		if (dp >= 0.0) != (dq >= 0.0):
			_c[o] = p.lerp(q, dp / (dp - dq))
			o += 1
		if dq >= 0.0:
			_c[o] = q
			o += 1
		p = q
		dp = dq
	var t := _d
	_d = _c
	_c = t
	_dn = o


## Transforms the design polygon into the output scratch polygon (sp / sn) with xf.
func commit() -> void:
	if sp.size() < _dn:
		sp.resize(_dn + 32)
	var x := xf
	for i in _dn:
		sp[i] = x * _d[i]
	sn = _dn


# ---------------------------------------------------------------- emit scratch polygon (output space)

## Filled polygon (star-shaped around its centroid) with an optional 1-px anti-aliased fringe.
func fill(col: Color, fringe: bool = true) -> void:
	var n := sn
	if n < 3:
		return
	need(n * 2 + 1, n * 9)
	var c := Vector2.ZERO
	for i in n:
		c += sp[i]
	c /= float(n)
	var v0 := nv
	var wh := white
	pts[v0] = c
	cols[v0] = col
	uvs[v0] = wh
	var w := ni
	for i in n:
		var v := v0 + 1 + i
		pts[v] = sp[i]
		cols[v] = col
		uvs[v] = wh
		idx[w] = v0
		idx[w + 1] = v
		idx[w + 2] = v + 1 if i + 1 < n else v0 + 1
		w += 3
	nv = v0 + 1 + n
	if fringe:
		var area := 0.0
		var pv := sp[n - 1]
		for i in n:
			var q := sp[i]
			area += pv.x * q.y - q.x * pv.y
			pv = q
		var sg := aa if area >= 0.0 else -aa
		var clear := Color(col.r, col.g, col.b, 0.0)
		var vf := nv
		for i in n:
			var a := sp[i - 1] if i > 0 else sp[n - 1]
			var b := sp[i + 1] if i + 1 < n else sp[0]
			var t := b - a
			var tl := t.length()
			var nrm := Vector2(t.y, -t.x) * (sg / tl) if tl > 0.0001 else Vector2.ZERO
			var v := vf + i
			pts[v] = sp[i] + nrm
			cols[v] = clear
			uvs[v] = wh
			var j := i + 1 if i + 1 < n else 0
			var ia := v0 + 1 + i
			var ib := v0 + 1 + j
			var oa := v
			var ob := vf + j
			idx[w] = ia
			idx[w + 1] = oa
			idx[w + 2] = ob
			idx[w + 3] = ia
			idx[w + 4] = ob
			idx[w + 5] = ib
			w += 6
		nv = vf + n
	ni = w


## Anti-aliased stroke along the scratch polygon. closed: loop; caps: round end caps (open strokes).
func stroke(width: float, col: Color, closed: bool = false, caps: bool = true) -> void:
	var n := sn
	if n < 2:
		return
	var hw := width * 0.5
	if hw < 0.5:
		col.a *= hw * 2.0
		hw = 0.5
	var core := maxf(hw - aa * 0.5, 0.25)
	var outer := hw + aa * 0.5
	var segs := n if closed else n - 1
	need(n * 4, segs * 18)
	var clear := Color(col.r, col.g, col.b, 0.0)
	var wh := white
	var v0 := nv
	for i in n:
		var p := sp[i]
		var prv: Vector2
		var nxt: Vector2
		if i > 0:
			prv = sp[i - 1]
		elif closed:
			prv = sp[n - 1]
		else:
			prv = p
		if i + 1 < n:
			nxt = sp[i + 1]
		elif closed:
			nxt = sp[0]
		else:
			nxt = p
		var t1 := p - prv
		var t2 := nxt - p
		var l1 := t1.length()
		var l2 := t2.length()
		var n1 := Vector2(-t1.y, t1.x) / l1 if l1 > 0.0001 else Vector2.ZERO
		var n2 := Vector2(-t2.y, t2.x) / l2 if l2 > 0.0001 else Vector2.ZERO
		if n1 == Vector2.ZERO:
			n1 = n2
		if n2 == Vector2.ZERO:
			n2 = n1
		var m := n1 + n2
		var ml := m.length()
		if ml > 0.0001:
			m /= ml
			m /= maxf(m.dot(n1), 0.45)
		else:
			m = n1
		var v := v0 + i * 4
		pts[v] = p + m * outer
		pts[v + 1] = p + m * core
		pts[v + 2] = p - m * core
		pts[v + 3] = p - m * outer
		cols[v] = clear
		cols[v + 1] = col
		cols[v + 2] = col
		cols[v + 3] = clear
		uvs[v] = wh
		uvs[v + 1] = wh
		uvs[v + 2] = wh
		uvs[v + 3] = wh
	var w := ni
	for s in segs:
		var a := v0 + s * 4
		var b := v0 + (s + 1 if s + 1 < n else 0) * 4
		for k in 3:
			idx[w] = a + k
			idx[w + 1] = b + k
			idx[w + 2] = b + k + 1
			idx[w + 3] = a + k
			idx[w + 4] = b + k + 1
			idx[w + 5] = a + k + 1
			w += 6
	nv = v0 + n * 4
	ni = w
	if caps and not closed:
		var cs := Vector2(hw + aa * 0.4, hw + aa * 0.4) * 2.0
		sprite_at(Art.A_DISC, sp[0], cs, col)
		sprite_at(Art.A_DISC, sp[n - 1], cs, col)


## Convenience: design polygon -> output, then fill and/or outline.
func d_fill(col: Color, fringe: bool = true) -> void:
	commit()
	fill(col, fringe)


func d_stroke(width_design: float, col: Color, closed: bool = false, caps: bool = true) -> void:
	commit()
	stroke(width_design * xf.x.length(), col, closed, caps)
