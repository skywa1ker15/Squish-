class_name DropletField
extends Node2D
## Pooled energy droplets drawn in one canvas item (owner: world agent). Child of the LevelGenerator, so
## droplet positions are World-local. Kinds: "common", "rare", "multi", "heart".
## Data lives in packed arrays (no node per droplet); active droplets are packed at [0, _n).

signal collected(kind: String, pos: Vector2, color: Color, blob: Blob)   ## pos in SCREEN coords

const CAP := 320
const KINDS := ["common", "rare", "multi", "heart"]
const K_COMMON := 0
const K_RARE := 1
const K_MULTI := 2
const K_HEART := 3
const ABSORB_TIME := 0.12
const RADIUS := [13.5, 16.0, 21.0, 18.0]     ## visual body radius per kind
const PICK_RADIUS := [18.0, 21.0, 25.0, 23.0]
const MULTI_A := Color("ff5cc8")
const MULTI_B := Color("7b5cff")
const HEART_C := Color("ff4f8b")

var _n := 0
var _pos := PackedVector2Array()
var _kind := PackedInt32Array()
var _col := PackedColorArray()
var _phase := PackedFloat32Array()
var _state := PackedInt32Array()      ## 0 idle, 1 absorbing
var _anim := PackedFloat32Array()
var _vel := PackedVector2Array()      ## drift velocity (idle) / absorb start (absorbing)
var _blob: Array = []

var _palette: Array[Color] = [Color("5ef2d0"), Color("ffe066"), Color("c792ff")]
var _rare := Color("ffd700")
var _rng := RandomNumberGenerator.new()
var _time := 0.0
var _view_local := Rect2(-100, -100000, 920, 200000)
var _font: Font = null

# cached unit shapes
var _drop_pts := PackedVector2Array()
var _drop_light := PackedFloat32Array()
var _grad_cache: Dictionary = {}
var _cur_center := Vector2.ZERO
var _cur_scale := 1.0


func _init() -> void:
	_pos.resize(CAP)
	_kind.resize(CAP)
	_col.resize(CAP)
	_phase.resize(CAP)
	_state.resize(CAP)
	_anim.resize(CAP)
	_vel.resize(CAP)
	_blob.resize(CAP)
	_build_shapes()


func setup(theme_id: String, p_seed: int) -> void:
	var st: Dictionary = ThemeStyles.get_style(theme_id)
	var arr: Variant = st.get("droplet_colors", [])
	_palette.clear()
	if arr is Array:
		for c in arr:
			if c is Color:
				_palette.append(c)
	if _palette.is_empty():
		_palette = [Color("5ef2d0"), Color("ffe066"), Color("c792ff")]
	var rc: Variant = st.get("rare_color", Color("ffd700"))
	_rare = rc if rc is Color else Color("ffd700")
	_rng.seed = p_seed ^ 0x5eed
	_grad_cache.clear()
	clear()


func spawn(kind: String, local_pos: Vector2) -> void:
	if _n >= CAP:
		_remove(0)
	var k := KINDS.find(kind)
	if k < 0:
		k = K_COMMON
	var i := _n
	_n += 1
	_pos[i] = local_pos
	_kind[i] = k
	match k:
		K_RARE:
			_col[i] = _rare
		K_MULTI:
			_col[i] = MULTI_A
		K_HEART:
			_col[i] = HEART_C
		_:
			_col[i] = _palette[_rng.randi() % _palette.size()]
	_phase[i] = _rng.randf() * TAU
	_state[i] = 0
	_anim[i] = 0.0
	_vel[i] = Vector2.ZERO
	_blob[i] = null


## Magnet attraction + collection against blobs (Array[Blob]); plays absorb animation; emits `collected`.
func update_field(dt: float, blobs: Array, view: Rect2) -> void:
	_time += dt
	var host := get_parent()
	if host != null and host.has_method("observe_blobs"):
		host.observe_blobs(blobs)
	var xf := get_global_transform()
	var inv := xf.affine_inverse()
	var vtl := inv * view.position
	var vbr := inv * view.end
	_view_local = Rect2(vtl, vbr - vtl).abs().grow(60.0)
	var bottom_screen := view.end.y + 90.0
	var i := _n - 1
	while i >= 0:
		if _state[i] == 1:
			_anim[i] += dt
			var b: Variant = _blob[i]
			if _anim[i] >= ABSORB_TIME or b == null or not is_instance_valid(b):
				_remove(i)
		else:
			var sp: Vector2 = xf * _pos[i]
			if sp.y > bottom_screen:
				_remove(i)
			else:
				_update_idle(i, sp, dt, blobs, inv)
		i -= 1
	queue_redraw()


func _update_idle(i: int, sp: Vector2, dt: float, blobs: Array, inv: Transform2D) -> void:
	var k := _kind[i]
	var best: Object = null
	var best_d := INF
	for b in blobs:
		if b == null or not is_instance_valid(b) or b.dead:
			continue
		var d: float = sp.distance_to(b.center)
		if d < best_d:
			best_d = d
			best = b
	if best == null:
		_vel[i] = _vel[i] * maxf(0.0, 1.0 - dt * 4.0)
		_pos[i] += _vel[i] * dt
		return
	var brad: float = best.radius
	# collection: inside the blob outline (or close to its centre)
	var pick: float = PICK_RADIUS[k]
	var hit := best_d < brad * 0.92 + pick * 0.6
	if not hit and best_d < brad * 1.6 + pick:
		var pts: PackedVector2Array = best.points
		if pts.size() >= 3:
			if Geometry2D.is_point_in_polygon(sp, pts):
				hit = true
			else:
				var n := pts.size()
				for j in n:
					var q := Geometry2D.get_closest_point_to_segment(sp, pts[j], pts[(j + 1) % n])
					if q.distance_squared_to(sp) < pick * pick * 0.36:
						hit = true
						break
	if hit:
		_state[i] = 1
		_anim[i] = 0.0
		_vel[i] = _pos[i]
		_blob[i] = best
		collected.emit(KINDS[k], sp, _col[i], best)
		return
	# magnet drift
	var reach := Tuning.MAGNET_RADIUS + brad * 0.5
	if best_d < reach:
		var f := 1.0 - best_d / reach
		var pull := lerpf(160.0, 980.0, f * f)
		var dir: Vector2 = (best.center - sp) / maxf(best_d, 0.001)
		var local_dir := (inv.basis_xform(dir)).normalized()
		_vel[i] = _vel[i].lerp(local_dir * pull, 1.0 - exp(-dt * 9.0))
	else:
		_vel[i] = _vel[i] * maxf(0.0, 1.0 - dt * 4.0)
	_pos[i] += _vel[i] * dt


func _remove(i: int) -> void:
	var last := _n - 1
	if i != last:
		_pos[i] = _pos[last]
		_kind[i] = _kind[last]
		_col[i] = _col[last]
		_phase[i] = _phase[last]
		_state[i] = _state[last]
		_anim[i] = _anim[last]
		_vel[i] = _vel[last]
		_blob[i] = _blob[last]
	_blob[last] = null
	_n = last


func active_count() -> int:
	return _n


## Local positions of idle droplets (for tests / tutorials).
func get_positions() -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in _n:
		if _state[i] == 0:
			out.append(_pos[i])
	return out


## Number of live droplets of a kind ("common", "rare", "multi", "heart").
func count_kind(kind: String) -> int:
	var k := KINDS.find(kind)
	var c := 0
	for i in _n:
		if _kind[i] == k:
			c += 1
	return c


func clear() -> void:
	for i in _n:
		_blob[i] = null
	_n = 0
	queue_redraw()


# ---------------------------------------------------------------------------------------------------------------
# Drawing (all geometry cached; per-frame work is transforms + draw calls only)
# ---------------------------------------------------------------------------------------------------------------

var _body: Array = []          ## per kind (common, rare): teardrop polygon
var _body_line: Array = []
var _hl: Array = []
var _star := PackedVector2Array()
var _star_rim := PackedVector2Array()
var _star_rim_line := PackedVector2Array()
var _star_cols := PackedColorArray()
var _star_hl := PackedVector2Array()
var _heart := PackedVector2Array()
var _heart_rim := PackedVector2Array()
var _heart_rim_line := PackedVector2Array()
var _heart_cols := PackedColorArray()
var _heart_hl := PackedVector2Array()
var _fan_cache: Dictionary = {}
var _ray := PackedVector2Array()
var _spark := PackedVector2Array()


func _build_shapes() -> void:
	# unit teardrop: circle bottom + tip at (0, -1.95)
	var th := acos(1.0 / 1.95)
	var a_start := -PI * 0.5 + th
	var a_end := -PI * 0.5 - th + TAU
	_drop_pts = PackedVector2Array([Vector2(0, -1.95)])
	for i in 23:
		var ang := lerpf(a_start, a_end, float(i) / 22.0)
		_drop_pts.append(Vector2(cos(ang), sin(ang)))
	_drop_light.resize(_drop_pts.size())
	for i in _drop_pts.size():
		_drop_light[i] = clampf(_drop_pts[i].normalized().dot(Vector2(-0.55, -0.83)) * 0.5 + 0.5, 0.0, 1.0)
	var hl_unit := PackedVector2Array()
	for i in 14:
		var a3 := TAU * float(i) / 14.0
		hl_unit.append(Vector2(cos(a3) * 0.22, sin(a3) * 0.42).rotated(0.5) + Vector2(-0.38, -0.32))
	_body.clear()
	_body_line.clear()
	_hl.clear()
	for k in 2:
		var r: float = RADIUS[k]
		var cen := Vector2(0, r * 0.35)
		var b := _scaled(_drop_pts, r, cen)
		_body.append(b)
		_body_line.append(_closed(b))
		_hl.append(_scaled(hl_unit, r, cen))
	# star (multi)
	var star_unit := PackedVector2Array()
	for i in 10:
		var ang2 := -PI * 0.5 + TAU * float(i) / 10.0
		star_unit.append(Vector2(cos(ang2), sin(ang2)) * (1.0 if i % 2 == 0 else 0.48))
	var rs: float = RADIUS[K_MULTI]
	_star = _scaled(star_unit, rs)
	_star_rim = _scaled(star_unit, rs * 1.18)
	_star_rim_line = _closed(_star_rim)
	_star_cols.resize(_star.size())
	for j in _star.size():
		_star_cols[j] = MULTI_A.lightened(0.25).lerp(MULTI_B, clampf(_star[j].y / (rs * 2.0) + 0.5, 0.0, 1.0))
	_star_hl = _scaled(hl_unit, rs * 0.75, Vector2(-1, 1))
	# heart
	var heart_unit := PackedVector2Array()
	for i in 40:
		var tt := TAU * float(i) / 40.0
		heart_unit.append(Vector2(16.0 * pow(sin(tt), 3), -(13.0 * cos(tt) - 5.0 * cos(2.0 * tt) - 2.0 * cos(3.0 * tt) - cos(4.0 * tt))) / 16.0)
	var rh: float = RADIUS[K_HEART]
	_heart = _scaled(heart_unit, rh)
	_heart_rim = _scaled(heart_unit, rh * 1.16, Vector2(0, 0.5))
	_heart_rim_line = _closed(_heart_rim)
	_heart_cols.resize(_heart.size())
	for j in _heart.size():
		var w := clampf(_heart[j].normalized().dot(Vector2(-0.6, -0.8)) * 0.5 + 0.5, 0.0, 1.0)
		_heart_cols[j] = HEART_C.darkened(0.25).lerp(HEART_C.lightened(0.35), w)
	_heart_hl = _scaled(hl_unit, rh * 0.62, Vector2(-rh * 0.12, -rh * 0.05))
	_ray = PackedVector2Array([Vector2(0, -0.28), Vector2(1, 0), Vector2(0, 0.28)])
	_spark = PackedVector2Array()
	for j in 8:
		var ang3 := TAU * float(j) / 8.0
		_spark.append(Vector2(cos(ang3), sin(ang3)) * (1.0 if j % 2 == 0 else 0.24))


func _drop_colors(c: Color) -> PackedColorArray:
	var key := c.to_rgba32()
	if _grad_cache.has(key):
		return _grad_cache[key]
	var cols := PackedColorArray()
	cols.resize(_drop_pts.size())
	var lit := c.lightened(0.6)
	var shade := c.darkened(0.14)
	for i in _drop_pts.size():
		var w := _drop_light[i]
		cols[i] = shade.lerp(c, clampf(w * 1.6, 0.0, 1.0)).lerp(lit, clampf((w - 0.6) * 2.5, 0.0, 1.0))
	_grad_cache[key] = cols
	return cols


func _get_font() -> Font:
	if _font == null:
		var base: Variant = load("res://assets/fonts/Fredoka.ttf")
		if base is Font:
			var fv := FontVariation.new()
			fv.base_font = base
			fv.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 700}
			_font = fv
		else:
			_font = ThemeDB.fallback_font
	return _font


func _draw() -> void:
	var tm := _time
	var inv := get_global_transform().affine_inverse()
	for i in _n:
		var p := _pos[i]
		if not _view_local.has_point(p):
			continue
		var k := _kind[i]
		var c := _col[i]
		var ph := _phase[i]
		var center := p + Vector2(0, sin(tm * 2.6 + ph) * 3.0)
		if _state[i] == 1:
			var f := clampf(_anim[i] / ABSORB_TIME, 0.0, 1.0)
			var b: Variant = _blob[i]
			var start: Vector2 = _vel[i]
			var target := start
			if b != null and is_instance_valid(b):
				target = inv * (b.center as Vector2)
			var e := f * f * (3.0 - 2.0 * f)
			center = start.lerp(target, e)
			var to := target - start
			var rot := to.angle() + PI * 0.5 if to.length_squared() > 1.0 else 0.0
			draw_set_transform(center, rot, Vector2(lerpf(1.0, 0.35, f), lerpf(1.0, 2.1, f) * (1.0 - f * 0.4)))
			_draw_kind(k, c, tm, ph, 1.0 - f * f, true)
			continue
		var rot2 := sin(tm * 1.7 + ph) * 0.12
		var sc := 1.0
		if k == K_HEART:
			var beat := fposmod(tm * 1.4 + ph, 1.0)
			sc = 1.0 + 0.12 * exp(-beat * 9.0) + (0.07 * exp(-(beat - 0.22) * 9.0) if beat > 0.22 else 0.0)
			rot2 *= 0.5
		elif k == K_MULTI:
			rot2 = tm * 0.9 + ph
			sc = 1.0 + 0.06 * sin(tm * 5.0 + ph)
		_cur_center = center
		_cur_scale = sc
		draw_set_transform(center, rot2, Vector2(sc, sc))
		_draw_kind(k, c, tm, ph, 1.0, false)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_kind(k: int, c: Color, tm: float, ph: float, alpha: float, absorbing: bool) -> void:
	match k:
		K_RARE:
			_draw_rare(c, tm, ph, alpha, absorbing)
		K_MULTI:
			_draw_multi(tm, ph, alpha, absorbing)
		K_HEART:
			_draw_heart(tm, ph, alpha, absorbing)
		_:
			_draw_drop(K_COMMON, c, tm, ph, alpha, absorbing)


## Cached radial glow (triangle fan) keyed by kind + colour.
func _fan(key: int, r: float, c_in: Color, c_out: Color) -> void:
	var ck := key * 1000003 + c_in.to_rgba32()
	var entry: Array = _fan_cache.get(ck, [])
	if entry.is_empty():
		var pts := PackedVector2Array([Vector2.ZERO])
		var cols := PackedColorArray([c_in])
		var idx := PackedInt32Array()
		var n := 18
		for j in n:
			var ang := TAU * float(j) / float(n)
			pts.append(Vector2(cos(ang), sin(ang)) * r)
			cols.append(c_out)
		for j in n:
			idx.append_array(PackedInt32Array([0, 1 + j, 1 + (j + 1) % n]))
		entry = [pts, cols, idx]
		if _fan_cache.size() > 64:
			_fan_cache.clear()
		_fan_cache[ck] = entry
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), entry[2], entry[0], entry[1])


func _scaled(src: PackedVector2Array, s: float, off: Vector2 = Vector2.ZERO) -> PackedVector2Array:
	var out := src.duplicate()
	for j in out.size():
		out[j] = out[j] * s + off
	return out


func _draw_drop(k: int, c: Color, tm: float, ph: float, alpha: float, absorbing: bool) -> void:
	var r: float = RADIUS[k]
	var cen := Vector2(0, r * 0.35)
	if not absorbing and k == K_COMMON:
		_fan(10 + k, r * 2.3, Color(c, 0.33), Color(c, 0.0))
	var cols := _drop_colors(c)
	if alpha < 0.999:
		cols = cols.duplicate()
		for j in cols.size():
			cols[j].a *= alpha
	draw_polygon(_body[k], cols)
	draw_polyline(_body_line[k], Color(c.darkened(0.45), 0.85 * alpha), 1.6, true)
	draw_colored_polygon(_hl[k], Color(1, 1, 1, 0.78 * alpha))
	draw_circle(cen + Vector2(r * 0.42, r * 0.3), r * 0.12, Color(1, 1, 1, 0.55 * alpha))
	if not absorbing:
		var g := sin(tm * 1.3 + ph * 2.0)
		if g > 0.9:
			var s := (g - 0.9) * 10.0
			_sparkle(cen + Vector2(r * 0.65, -r * 1.25), r * 0.75 * s, Color(1, 1, 1, alpha * s), tm * 2.0)


func _draw_rare(c: Color, tm: float, ph: float, alpha: float, absorbing: bool) -> void:
	var r: float = RADIUS[K_RARE]
	if not absorbing:
		_fan(20, r * 3.0, Color(c.lightened(0.2), 0.5), Color(c, 0.0))
		var rc := Color(c.lightened(0.45), 0.5)
		for j in 8:
			var ang := tm * 0.8 + TAU * float(j) / 8.0
			var L := r * (2.5 + 0.6 * sin(tm * 3.0 + j * 1.7))
			draw_set_transform(_cur_center, ang, Vector2(L, r * 0.8))
			draw_colored_polygon(_ray, rc)
		draw_set_transform(_cur_center, sin(tm * 1.7 + ph) * 0.12, Vector2.ONE)
	_draw_drop(K_RARE, c, tm, ph, alpha, true)
	_sparkle(Vector2(r * 0.28, r * 0.62), r * 0.42, Color(1, 1, 1, 0.9 * alpha), tm * 1.5)
	if not absorbing:
		for j in 3:
			var aa := -tm * 1.6 + TAU * float(j) / 3.0 + ph
			var tw := 0.5 + 0.5 * sin(tm * 6.0 + j * 2.0)
			_sparkle(Vector2(cos(aa), sin(aa) * 0.8) * r * 2.0, 4.0 + 3.0 * tw, Color(1, 1, 0.85, alpha * (0.5 + 0.5 * tw)), 0.0)


func _draw_multi(tm: float, ph: float, alpha: float, absorbing: bool) -> void:
	var r: float = RADIUS[K_MULTI]
	if not absorbing:
		_fan(30, r * 2.6, Color(MULTI_A, 0.5), Color(MULTI_B, 0.0))
	draw_colored_polygon(_star_rim, Color(1, 1, 1, 0.92 * alpha))
	if alpha < 0.999:
		var cols := _star_cols.duplicate()
		for j in cols.size():
			cols[j].a *= alpha
		draw_polygon(_star, cols)
	else:
		draw_polygon(_star, _star_cols)
	draw_polyline(_star_rim_line, Color(MULTI_B.darkened(0.4), 0.8 * alpha), 1.5, true)
	draw_colored_polygon(_star_hl, Color(1, 1, 1, 0.45 * alpha))
	if not absorbing:
		# text stays upright: drop the rotation for this part
		draw_set_transform(_cur_center, 0.0, Vector2(_cur_scale, _cur_scale))
		var font := _get_font()
		var fs := 18
		var txt := "x2"
		var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var pos := Vector2(-tw * 0.5, fs * 0.36)
		draw_string_outline(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color(MULTI_B.darkened(0.45), alpha))
		draw_string(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, alpha))


func _draw_heart(tm: float, ph: float, alpha: float, absorbing: bool) -> void:
	var r: float = RADIUS[K_HEART]
	if not absorbing:
		_fan(40, r * 2.5, Color(HEART_C, 0.45), Color(HEART_C, 0.0))
	draw_colored_polygon(_heart_rim, Color(1, 1, 1, 0.95 * alpha))
	if alpha < 0.999:
		var cols := _heart_cols.duplicate()
		for j in cols.size():
			cols[j].a *= alpha
		draw_polygon(_heart, cols)
	else:
		draw_polygon(_heart, _heart_cols)
	draw_polyline(_heart_rim_line, Color(HEART_C.darkened(0.5), 0.7 * alpha), 1.5, true)
	draw_colored_polygon(_heart_hl, Color(1, 1, 1, 0.7 * alpha))
	if not absorbing:
		_sparkle(Vector2(r * 0.7, -r * 0.8), 4.0 + 2.0 * sin(tm * 5.0 + ph), Color(1, 1, 1, 0.85 * alpha), 0.0)


func _sparkle(c: Vector2, s: float, col: Color, rot: float) -> void:
	if s <= 0.3:
		return
	var pts := PackedVector2Array()
	pts.resize(8)
	var cr := cos(rot)
	var sr := sin(rot)
	for j in 8:
		var v := _spark[j] * s
		pts[j] = c + Vector2(v.x * cr - v.y * sr, v.x * sr + v.y * cr)
	draw_colored_polygon(pts, col)


func _closed(pts: PackedVector2Array) -> PackedVector2Array:
	var o := pts.duplicate()
	o.append(pts[0])
	return o
