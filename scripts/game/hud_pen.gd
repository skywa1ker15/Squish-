extends RefCounted
## Batched drawing "pen" for the custom-drawn game UI. It mimics the CanvasItem draw_* calls used by
## game_art.gd (polygons, polylines, arcs, circles, lines, strings, draw_set_transform) but collects every
## filled / stroked shape into ONE vertex-coloured triangle array per run of shapes, submitted with
## RenderingServer.canvas_item_add_triangle_array. In gl_compatibility every draw_polygon / draw_polyline /
## draw_circle is its own draw call; through the pen a whole widget costs ~1 draw call per text/shape switch.
##
## Usage (inside a CanvasItem's _draw()):
##   pen.begin(self) ; Art.glossy_disc(pen, ...) ; Art.text(pen, ...) ; pen.end()
## Text is forwarded to the canvas item (glyph quads batch by font texture); shapes are pre-transformed on
## the CPU so the canvas transform only changes around text.

var ci: CanvasItem = null
var _rid := RID()
var _xf := Transform2D.IDENTITY          ## current user transform (draw_set_transform)
var _sc := 1.0                           ## approx. uniform scale of _xf (line widths)
var _ci_xf := Transform2D.IDENTITY       ## transform last set on the canvas item
var _pts := PackedVector2Array()
var _cols := PackedColorArray()
var _idx := PackedInt32Array()
var _n := 0                              ## used vertices
var _ni := 0                             ## used indices
var _tmp := PackedVector2Array()
var _nrm := PackedVector2Array()
var draw_calls := 0                      ## submitted batches since begin() (debug/tests)


func begin(p_ci: CanvasItem) -> void:
	ci = p_ci
	_rid = ci.get_canvas_item()
	_xf = Transform2D.IDENTITY
	_sc = 1.0
	_ci_xf = Transform2D.IDENTITY
	_n = 0
	_ni = 0
	draw_calls = 0


func end() -> void:
	_flush()
	if _ci_xf != Transform2D.IDENTITY:
		ci.draw_set_transform_matrix(Transform2D.IDENTITY)
		_ci_xf = Transform2D.IDENTITY
	ci = null


func _flush() -> void:
	if _ni == 0:
		return
	if _ci_xf != Transform2D.IDENTITY:
		ci.draw_set_transform_matrix(Transform2D.IDENTITY)
		_ci_xf = Transform2D.IDENTITY
	var idx := _idx.slice(0, _ni)
	var pts := _pts.slice(0, _n)
	var cols := _cols.slice(0, _n)
	RenderingServer.canvas_item_add_triangle_array(_rid, idx, pts, cols)
	draw_calls += 1
	_n = 0
	_ni = 0


func _reserve(nv: int, ni: int) -> void:
	if _n + nv > _pts.size():
		var s := maxi(_pts.size() * 2, _n + nv + 64)
		_pts.resize(s)
		_cols.resize(s)
	if _ni + ni > _idx.size():
		_idx.resize(maxi(_idx.size() * 2, _ni + ni + 192))


# ------------------------------------------------------------------ transform

func draw_set_transform(pos: Vector2, rot: float = 0.0, scale: Vector2 = Vector2.ONE) -> void:
	draw_set_transform_matrix(Transform2D(rot, scale, 0.0, pos))


func draw_set_transform_matrix(xf: Transform2D) -> void:
	_xf = xf
	_sc = sqrt(absf(xf.determinant()))


# ------------------------------------------------------------------ filled shapes

func _add_fan_or_tris(pts: PackedVector2Array, colors: PackedColorArray, col: Color, per_vertex: bool) -> void:
	var n := pts.size()
	if n < 3:
		return
	var tri := Geometry2D.triangulate_polygon(pts)
	var nt := tri.size()
	if nt == 0:
		# degenerate / self-intersecting: plain fan
		nt = (n - 2) * 3
		tri.resize(nt)
		for i in n - 2:
			tri[i * 3] = 0
			tri[i * 3 + 1] = i + 1
			tri[i * 3 + 2] = i + 2
	_reserve(n, nt)
	var base := _n
	var ident := _xf == Transform2D.IDENTITY
	for i in n:
		_pts[base + i] = pts[i] if ident else _xf * pts[i]
		_cols[base + i] = colors[i] if per_vertex else col
	for i in nt:
		_idx[_ni + i] = base + tri[i]
	_n += n
	_ni += nt


func draw_colored_polygon(points: PackedVector2Array, color: Color, _uvs: PackedVector2Array = PackedVector2Array(),
		_texture: Texture2D = null) -> void:
	if color.a <= 0.0:
		return
	_add_fan_or_tris(points, PackedColorArray(), color, false)


func draw_polygon(points: PackedVector2Array, colors: PackedColorArray, _uvs: PackedVector2Array = PackedVector2Array(),
		_texture: Texture2D = null) -> void:
	if colors.size() == 1:
		_add_fan_or_tris(points, colors, colors[0], false)
	elif colors.size() == points.size():
		_add_fan_or_tris(points, colors, Color.WHITE, true)


## Convex fan around c (cheap circle / disc).
func draw_circle(pos: Vector2, radius: float, color: Color, filled: bool = true, width: float = -1.0,
		antialiased: bool = false) -> void:
	if color.a <= 0.0 or radius <= 0.0:
		return
	var seg := clampi(int(radius * _sc * 0.7), 10, 48)
	if not filled:
		draw_arc(pos, radius, 0.0, TAU, seg + 1, color, width, antialiased)
		return
	_reserve(seg + 1, seg * 3)
	var base := _n
	_pts[base] = _xf * pos
	_cols[base] = color
	for i in seg:
		var a := TAU * float(i) / float(seg)
		_pts[base + 1 + i] = _xf * (pos + Vector2(cos(a), sin(a)) * radius)
		_cols[base + 1 + i] = color
	for i in seg:
		_idx[_ni + i * 3] = base
		_idx[_ni + i * 3 + 1] = base + 1 + i
		_idx[_ni + i * 3 + 2] = base + 1 + (i + 1) % seg
	_n += seg + 1
	_ni += seg * 3


func draw_rect(rect: Rect2, color: Color, filled: bool = true, width: float = -1.0, _aa: bool = false) -> void:
	var p := PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])
	if filled:
		_add_fan_or_tris(p, PackedColorArray(), color, false)
	else:
		p.append(rect.position)
		draw_polyline(p, color, width, false)


# ------------------------------------------------------------------ strokes

func draw_line(from: Vector2, to: Vector2, color: Color, width: float = -1.0, antialiased: bool = false) -> void:
	_tmp.resize(2)
	_tmp[0] = from
	_tmp[1] = to
	draw_polyline(_tmp, color, width, antialiased)


func draw_arc(center: Vector2, radius: float, start_angle: float, end_angle: float, point_count: int, color: Color,
		width: float = -1.0, antialiased: bool = false) -> void:
	if point_count < 2:
		return
	var pts := PackedVector2Array()
	pts.resize(point_count)
	for i in point_count:
		var a := lerpf(start_angle, end_angle, float(i) / float(point_count - 1))
		pts[i] = center + Vector2(cos(a), sin(a)) * radius
	draw_polyline(pts, color, width, antialiased)


## Thick polyline as a mitred quad strip (+ 1 px alpha feather when antialiased). A polyline whose last point
## equals its first is treated as closed.
func draw_polyline(points: PackedVector2Array, color: Color, width: float = -1.0, antialiased: bool = false) -> void:
	var n := points.size()
	if n < 2 or color.a <= 0.0:
		return
	var closed := n > 3 and points[0].is_equal_approx(points[n - 1])
	if closed:
		n -= 1
	var hw := maxf(absf(width), 1.0) * _sc * 0.5
	var fe := 1.0 if antialiased else 0.0
	_nrm.resize(n)
	if _tmp.size() < n:
		_tmp.resize(n)
	var ident := _xf == Transform2D.IDENTITY
	for i in n:
		_tmp[i] = points[i] if ident else _xf * points[i]
	for i in n:
		var p := _tmp[i]
		var d0 := Vector2.ZERO
		var d1 := Vector2.ZERO
		if i > 0 or closed:
			d0 = (p - _tmp[(i - 1 + n) % n]).normalized()
		if i < n - 1 or closed:
			d1 = (_tmp[(i + 1) % n] - p).normalized()
		if d0 == Vector2.ZERO:
			d0 = d1
		if d1 == Vector2.ZERO:
			d1 = d0
		var n0 := Vector2(-d0.y, d0.x)
		var nm := (n0 + Vector2(-d1.y, d1.x))
		var l := nm.length()
		if l < 0.001:
			nm = n0
		else:
			nm /= l
			var dt := nm.dot(n0)
			nm /= maxf(dt, 0.5)            # mitre, clamped to 2x
		_nrm[i] = nm
	var segs := n if closed else n - 1
	var vpp := 4 if fe > 0.0 else 2
	_reserve(n * vpp, segs * (18 if fe > 0.0 else 6))
	var base := _n
	var clear := Color(color, 0.0)
	for i in n:
		var p := _tmp[i]
		var nm := _nrm[i]
		var o := base + i * vpp
		if fe > 0.0:
			_pts[o] = p + nm * (hw + fe)
			_cols[o] = clear
			_pts[o + 1] = p + nm * hw
			_cols[o + 1] = color
			_pts[o + 2] = p - nm * hw
			_cols[o + 2] = color
			_pts[o + 3] = p - nm * (hw + fe)
			_cols[o + 3] = clear
		else:
			_pts[o] = p + nm * hw
			_cols[o] = color
			_pts[o + 1] = p - nm * hw
			_cols[o + 1] = color
	var k := _ni
	for s in segs:
		var a := base + s * vpp
		var b := base + ((s + 1) % n) * vpp
		for j in vpp - 1:
			_idx[k] = a + j
			_idx[k + 1] = b + j
			_idx[k + 2] = b + j + 1
			_idx[k + 3] = a + j
			_idx[k + 4] = b + j + 1
			_idx[k + 5] = a + j + 1
			k += 6
	_n += n * vpp
	_ni = k


# ------------------------------------------------------------------ text (forwarded)

func _text_xf() -> void:
	_flush()
	if _ci_xf != _xf:
		ci.draw_set_transform_matrix(_xf)
		_ci_xf = _xf


func draw_string(font: Font, pos: Vector2, text: String, alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT,
		width: float = -1.0, font_size: int = 16, modulate: Color = Color.WHITE) -> void:
	if modulate.a <= 0.0:
		return
	_text_xf()
	ci.draw_string(font, pos, text, alignment, width, font_size, modulate)


func draw_string_outline(font: Font, pos: Vector2, text: String, alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT,
		width: float = -1.0, font_size: int = 16, size: int = 1, modulate: Color = Color.WHITE) -> void:
	if modulate.a <= 0.0:
		return
	_text_xf()
	ci.draw_string_outline(font, pos, text, alignment, width, font_size, size, modulate)
