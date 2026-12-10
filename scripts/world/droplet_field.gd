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
var _ex := PackedFloat32Array()       ## 0..1 "excitement": a blob is near (sway / ripple)
var _blob: Array = []

var _palette: Array[Color] = [Color("5ef2d0"), Color("ffe066"), Color("c792ff")]
var _rare := Color("ffd700")
var _rng := RandomNumberGenerator.new()
var _time := 0.0
var _view_local := Rect2(-100, -100000, 920, 200000)
var _font: Font = null


func _init() -> void:
	_pos.resize(CAP)
	_kind.resize(CAP)
	_col.resize(CAP)
	_phase.resize(CAP)
	_state.resize(CAP)
	_anim.resize(CAP)
	_vel.resize(CAP)
	_ex.resize(CAP)
	_blob.resize(CAP)
	_atlas()


## Swap the palette for droplets spawned from now on (existing droplets keep their colour).
func set_theme(theme_id: String) -> void:
	var st: Dictionary = ThemeStyles.get_style(theme_id)
	var arr: Variant = st.get("droplet_colors", [])
	var pal: Array[Color] = []
	if arr is Array:
		for c in arr:
			if c is Color:
				pal.append(c)
	if not pal.is_empty():
		_palette = pal
	var rc: Variant = st.get("rare_color", Color("ffd700"))
	_rare = rc if rc is Color else Color("ffd700")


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
	clear()


## Spawn a droplet at a World-local position; optional initial drift velocity (local px/s, decays quickly).
func spawn(kind: String, local_pos: Vector2, vel: Vector2 = Vector2.ZERO) -> void:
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
	_vel[i] = vel
	_ex[i] = 0.0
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
		_ex[i] = maxf(0.0, _ex[i] - dt * 2.0)
		return
	var brad: float = best.radius
	var ex_t := clampf(1.0 - (best_d - brad) / 220.0, 0.0, 1.0)
	_ex[i] = move_toward(_ex[i], ex_t, dt * 3.0)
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
		_ex[i] = _ex[last]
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


## v1.2 powerups (agent B): MAGNET power-up pull. Idle droplets within `radius` of `screen_pos` fly toward it
## (faster when closer); collection still happens in update_field(). Call once per frame per blob, before
## update_field(). Returns how many droplets are being pulled.
func magnet_pull(screen_pos: Vector2, radius: float, dt: float) -> int:
	if radius <= 0.0 or dt <= 0.0:
		return 0
	var xf := get_global_transform()
	var inv := xf.affine_inverse()
	var lp := inv * screen_pos
	var r2 := radius * radius
	var cnt := 0
	for i in _n:
		if _state[i] != 0:
			continue
		var d := lp - _pos[i]
		var l2 := d.length_squared()
		if l2 > r2 or l2 < 1.0:
			continue
		var l := sqrt(l2)
		var f := 1.0 - l / radius
		var sp := lerpf(380.0, 1350.0, f * f)
		_pos[i] += d / l * minf(sp * dt, l)
		_vel[i] = _vel[i].lerp(d / l * sp * 0.4, 1.0 - exp(-dt * 8.0))
		_ex[i] = 1.0
		cnt += 1
	return cnt


# ---------------------------------------------------------------------------------------------------------------
# Drawing: every droplet is a few textured quads from ONE procedurally generated atlas texture, so the whole
# field renders as a single batch (one draw call), plus one more for the "x2" labels when multis are on screen.
# The atlas is built once per process (CPU, analytic AA) and cached in user:// for the next launch.
# ---------------------------------------------------------------------------------------------------------------

const CELL := 64
const ATLAS_VER := 2
enum { C_DROP, C_DROP_HL, C_GLOW, C_STAR, C_HEART, C_RAYS, C_SPARK, C_RING }
## Unit extent of each cell (half-size, in droplet-radius units) and its centre offset.
const DROP_EXT := 1.6
const DROP_OFF := -0.475   ## unit-space y of the drop cell centre
const STAR_EXT := 1.32
const GLOW_EXT := 1.0

static var _tex: Texture2D = null


static func _atlas() -> Texture2D:
	if _tex != null:
		return _tex
	var path := "user://droplet_atlas_v%d.png" % ATLAS_VER
	var img: Image = null
	if FileAccess.file_exists(path):
		img = Image.load_from_file(path)
		if img != null and (img.get_width() != CELL * 8 or img.get_height() != CELL):
			img = null
	if img == null:
		img = _build_atlas()
		img.save_png(path)
	_tex = ImageTexture.create_from_image(img)
	return _tex


static func _src(cell: int) -> Rect2:
	return Rect2(cell * CELL + 0.5, 0.5, CELL - 1.0, CELL - 1.0)


static func _build_atlas() -> Image:
	var img := Image.create(CELL * 8, CELL, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	# --- unit shapes
	var th := acos(1.0 / 1.95)
	var drop := PackedVector2Array([Vector2(0, -1.95)])
	for i in 31:
		var ang := lerpf(-PI * 0.5 + th, -PI * 0.5 - th + TAU, float(i) / 30.0)
		drop.append(Vector2(cos(ang), sin(ang)))
	var drop_in := _inset(drop, 0.12)
	var hl := PackedVector2Array()
	for i in 16:
		var a3 := TAU * float(i) / 16.0
		hl.append(Vector2(cos(a3) * 0.22, sin(a3) * 0.42).rotated(0.5) + Vector2(-0.38, -0.32))
	var star := PackedVector2Array()
	for i in 10:
		var a2 := -PI * 0.5 + TAU * float(i) / 10.0
		star.append(Vector2(cos(a2), sin(a2)) * (1.0 if i % 2 == 0 else 0.48))
	var star_rim := PackedVector2Array()
	for q in star:
		star_rim.append(q * 1.18)
	var star_in := _inset(star_rim, 0.07)
	var star_hl := PackedVector2Array()
	for q in hl:
		star_hl.append(q * 0.75 + Vector2(-0.05, 0.05))
	var heart := PackedVector2Array()
	for i in 48:
		var tt := TAU * float(i) / 48.0
		heart.append(Vector2(16.0 * pow(sin(tt), 3), -(13.0 * cos(tt) - 5.0 * cos(2.0 * tt) - 2.0 * cos(3.0 * tt) - cos(4.0 * tt))) / 16.0)
	var heart_rim := PackedVector2Array()
	for q in heart:
		heart_rim.append(q * 1.16 + Vector2(0, 0.03))
	var heart_in := _inset(heart_rim, 0.07)
	var heart_hl := PackedVector2Array()
	for q in hl:
		heart_hl.append(q * 0.62 + Vector2(-0.12, -0.05))
	var ldir := Vector2(-0.55, -0.83)
	var px := 1.0 / float(CELL)
	for py in CELL:
		for pxi in CELL:
			var fx := (float(pxi) + 0.5) / float(CELL) * 2.0 - 1.0
			var fy := (float(py) + 0.5) / float(CELL) * 2.0 - 1.0
			# 0: drop body (greyscale, tinted at draw time) with a darker outline band
			var u := Vector2(fx * DROP_EXT, fy * DROP_EXT + DROP_OFF)
			var aa := px * 2.0 * DROP_EXT * 0.75
			var cov := _cov(drop, u, aa)
			if cov > 0.0:
				var inner := _cov(drop_in, u, aa)
				var w := clampf(u.normalized().dot(ldir) * 0.5 + 0.5, 0.0, 1.0)
				var v := lerpf(0.84, 1.0, clampf(w * 1.6, 0.0, 1.0))
				var lum := lerpf(0.5, v, inner)
				img.set_pixel(pxi, py, Color(lum, lum, lum, cov * lerpf(0.9, 1.0, inner)))
			# 1: drop highlight overlay (white, untinted)
			var hc := _cov(hl, u, aa) * 0.8
			var dot := clampf((0.13 - u.distance_to(Vector2(0.42, 0.3))) / aa + 0.5, 0.0, 1.0) * 0.55
			var lit := clampf((u.normalized().dot(ldir) - 0.55) * 2.0, 0.0, 1.0) * _cov(drop_in, u, aa) * 0.35
			var ha := maxf(maxf(hc, dot), lit)
			if ha > 0.0:
				img.set_pixel(CELL + pxi, py, Color(1, 1, 1, ha))
			# 2: soft radial glow
			var rr := Vector2(fx, fy).length()
			if rr < 1.0:
				var gk := (1.0 - rr)
				img.set_pixel(CELL * 2 + pxi, py, Color(1, 1, 1, gk * gk))
			# 3: star (multi), pre-coloured
			var us := Vector2(fx, fy) * STAR_EXT
			var aas := px * 2.0 * STAR_EXT * 0.75
			var c_rim := _cov(star_rim, us, aas)
			if c_rim > 0.0:
				var c_in := _cov(star_in, us, aas)
				var c_body := _cov(star, us, aas)
				var g := clampf(us.y / 2.0 + 0.5, 0.0, 1.0)
				var body := MULTI_A.lightened(0.25).lerp(MULTI_B, g)
				var col := Color(MULTI_B.darkened(0.4)).lerp(Color(1, 1, 1), c_in).lerp(body, c_body)
				var shl := _cov(star_hl, us, aas) * 0.45
				col = col.lerp(Color(1, 1, 1), shl)
				img.set_pixel(CELL * 3 + pxi, py, Color(col, c_rim))
			# 4: heart, pre-coloured
			var h_rim := _cov(heart_rim, us, aas)
			if h_rim > 0.0:
				var h_in := _cov(heart_in, us, aas)
				var h_body := _cov(heart, us, aas)
				var hw := clampf(us.normalized().dot(Vector2(-0.6, -0.8)) * 0.5 + 0.5, 0.0, 1.0)
				var hbody := HEART_C.darkened(0.25).lerp(HEART_C.lightened(0.35), hw)
				var hcol := Color(HEART_C.darkened(0.5)).lerp(Color(1, 1, 1), h_in).lerp(hbody, h_body)
				hcol = hcol.lerp(Color(1, 1, 1), _cov(heart_hl, us, aas) * 0.7)
				img.set_pixel(CELL * 4 + pxi, py, Color(hcol, h_rim))
			# 5: 8 soft rays (rare)
			if rr < 1.0 and rr > 0.05:
				var ang4 := atan2(fy, fx)
				var sector := fposmod(ang4, TAU / 8.0) - TAU / 16.0
				var half := 0.2 * (1.0 - rr)
				var ray := clampf((half - absf(sector * rr)) / (px * 2.0) + 0.5, 0.0, 1.0)
				if ray > 0.0:
					img.set_pixel(CELL * 5 + pxi, py, Color(1, 1, 1, ray * (1.0 - rr * 0.7)))
			# 6: sparkle (4-point star + small diagonals)
			var ax := absf(fx)
			var ay := absf(fy)
			var sp := maxf(1.0 - (ax * 5.0 + ay), 1.0 - (ay * 5.0 + ax))
			var dx := (ax + ay) * 0.7071
			var dy := absf(ax - ay) * 0.7071
			sp = maxf(sp, 0.6 * (1.0 - (dy * 6.0 + dx * 1.6)))
			if sp > 0.0:
				img.set_pixel(CELL * 6 + pxi, py, Color(1, 1, 1, clampf(sp * 2.5, 0.0, 1.0)))
			# 7: thin ring (ripple)
			var ring := 1.0 - absf(rr - 0.86) / 0.08
			if ring > 0.0:
				img.set_pixel(CELL * 7 + pxi, py, Color(1, 1, 1, clampf(ring * 1.5, 0.0, 1.0)))
	return img


static func _inset(poly: PackedVector2Array, d: float) -> PackedVector2Array:
	var res: Array = Geometry2D.offset_polygon(poly, -d)
	return res[0] if res.size() > 0 else poly


## Approximate anti-aliased coverage of polygon at p (aa = one pixel in unit space): 1 inside, 0 outside,
## linear ramp over a pixel across the edge (distance to the closest edge only near the boundary).
static func _cov(poly: PackedVector2Array, p: Vector2, aa: float) -> float:
	var inside := Geometry2D.is_point_in_polygon(p, poly)
	var n := poly.size()
	var best := INF
	for j in n:
		var a := poly[j]
		var b := poly[(j + 1) % n]
		# cheap reject by bounding box
		if p.x < minf(a.x, b.x) - aa or p.x > maxf(a.x, b.x) + aa or p.y < minf(a.y, b.y) - aa or p.y > maxf(a.y, b.y) + aa:
			continue
		best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)))
	if best == INF:
		return 1.0 if inside else 0.0
	var sd := -best if inside else best
	return clampf(0.5 - sd / aa, 0.0, 1.0)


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


func _quad(cell: int, ext: float, off: Vector2, mod: Color) -> void:
	draw_texture_rect_region(_tex, Rect2(off.x - ext, off.y - ext, ext * 2.0, ext * 2.0), _src(cell), mod)


func _drop_quads(r: float, c: Color, alpha: float) -> void:
	var off := Vector2(0, (DROP_OFF + 0.35) * r)
	var e := DROP_EXT * r
	_quad(C_DROP, e, off, Color(c, alpha))
	_quad(C_DROP_HL, e, off, Color(1, 1, 1, alpha))


func _draw() -> void:
	if _n == 0:
		return
	var tex := _atlas()
	var tm := _time
	var inv := get_global_transform().affine_inverse()
	var labels: Array = []
	for i in _n:
		var p := _pos[i]
		if not _view_local.has_point(p):
			continue
		var k := _kind[i]
		var c := _col[i]
		var ph := _phase[i]
		var ex := _ex[i]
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
			var al := 1.0 - f * f
			match k:
				K_MULTI:
					_quad(C_STAR, STAR_EXT * RADIUS[K_MULTI], Vector2.ZERO, Color(1, 1, 1, al))
				K_HEART:
					_quad(C_HEART, STAR_EXT * RADIUS[K_HEART], Vector2.ZERO, Color(1, 1, 1, al))
				_:
					_drop_quads(RADIUS[k], c, al)
			continue
		# idle: bob + sway; a nearby blob makes it jiggle and send out ripples
		var rot2 := sin(tm * 1.7 + ph) * 0.12 + sin(tm * 11.0 + ph) * 0.22 * ex
		var sc := 1.0
		var sq := 1.0 + 0.12 * ex * sin(tm * 14.0 + ph)
		if k == K_HEART:
			var beat := fposmod(tm * 1.4 + ph, 1.0)
			sc = 1.0 + 0.12 * exp(-beat * 9.0) + (0.07 * exp(-(beat - 0.22) * 9.0) if beat > 0.22 else 0.0)
			rot2 *= 0.5
		elif k == K_MULTI:
			rot2 = tm * 0.9 + ph
			sc = 1.0 + 0.06 * sin(tm * 5.0 + ph)
		var r: float = RADIUS[k]
		# glow + ripple (unrotated)
		draw_set_transform(center, 0.0, Vector2.ONE)
		match k:
			K_COMMON:
				_quad(C_GLOW, r * 2.3, Vector2(0, r * 0.1), Color(c, 0.33 + 0.25 * ex))
			K_RARE:
				_quad(C_GLOW, r * 3.0, Vector2.ZERO, Color(c.lightened(0.2), 0.5))
			K_MULTI:
				_quad(C_GLOW, r * 2.6, Vector2.ZERO, Color(MULTI_A, 0.5))
			K_HEART:
				_quad(C_GLOW, r * 2.5, Vector2.ZERO, Color(HEART_C, 0.45))
		if ex > 0.25:
			var rp := fposmod(tm * 1.6 + ph * 0.3, 1.0)
			_quad(C_RING, r * (1.2 + 1.6 * rp), Vector2(0, r * 0.1), Color(c.lightened(0.4), (1.0 - rp) * 0.6 * ex))
		if k == K_RARE:
			draw_set_transform(center, tm * 0.8, Vector2.ONE)
			_quad(C_RAYS, r * (2.8 + 0.3 * sin(tm * 3.0)), Vector2.ZERO, Color(c.lightened(0.45), 0.55))
			draw_set_transform(center, -tm * 0.5 + 0.39, Vector2.ONE)
			_quad(C_RAYS, r * (2.2 + 0.3 * sin(tm * 2.3 + 1.0)), Vector2.ZERO, Color(c.lightened(0.6), 0.35))
		draw_set_transform(center, rot2, Vector2(sc / sq, sc * sq))
		match k:
			K_MULTI:
				_quad(C_STAR, STAR_EXT * r, Vector2.ZERO, Color.WHITE)
				labels.append(center)
			K_HEART:
				_quad(C_HEART, STAR_EXT * r, Vector2.ZERO, Color.WHITE)
				_quad(C_SPARK, 5.0 + 2.0 * sin(tm * 5.0 + ph), Vector2(r * 0.7, -r * 0.8), Color(1, 1, 1, 0.85))
			K_RARE:
				_drop_quads(r, c, 1.0)
				_quad(C_SPARK, r * 0.45, Vector2(r * 0.28, r * 0.62), Color(1, 1, 1, 0.9))
				for j in 3:
					var aa := -tm * 1.6 + TAU * float(j) / 3.0 + ph
					var tw := 0.5 + 0.5 * sin(tm * 6.0 + j * 2.0)
					_quad(C_SPARK, 4.0 + 3.0 * tw, Vector2(cos(aa), sin(aa) * 0.8) * r * 2.0, Color(1, 1, 0.85, 0.5 + 0.5 * tw))
			_:
				_drop_quads(r, c, 1.0)
				var g := sin(tm * 1.3 + ph * 2.0)
				if g > 0.9:
					var s := (g - 0.9) * 10.0
					_quad(C_SPARK, r * 0.75 * s, Vector2(r * 0.65, -r * 0.9), Color(1, 1, 1, s))
	# labels last (font texture = one more batch)
	if not labels.is_empty():
		var font := _get_font()
		var fs := 18
		var tw2 := font.get_string_size("x2", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var ol := Color(MULTI_B.darkened(0.45))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		for lc in labels:
			draw_string_outline(font, (lc as Vector2) + Vector2(-tw2 * 0.5, fs * 0.36), "x2", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, ol)
		for lc in labels:
			draw_string(font, (lc as Vector2) + Vector2(-tw2 * 0.5, fs * 0.36), "x2", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
