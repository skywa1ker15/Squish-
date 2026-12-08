class_name BlobTrail
extends Node2D
## Trail renderer following one or more blobs. Draws in screen space (keep this node at its parent's origin).
## Styles: goo, sparkle, bubbles, rainbow, flame, stars, hearts, neon, snow, pixel.
## Ribbons (goo / rainbow / neon / flame glow) are built from a short position history per slot; everything
## else uses one pooled particle buffer. Up to 2 slots (split halves).
## Rendering: everything (ribbons of both slots + all particles) goes into ONE triangle batch with the shared
## sprite atlas -> 1 draw call, plus 1 additive glow draw for glowy styles (skipped at Tuning.quality 0).
## Emission scales with Tuning.quality; nothing is redrawn while the trail is empty. Trail points drift with `drift` so the
## trail stays "in the world" while it scrolls: the game should set drift = Vector2(0, scroll_speed).

const Art := preload("res://scripts/blob/blob_art.gd")
const BatchScript := preload("res://scripts/blob/blob_batch.gd")

const STYLES := ["goo", "sparkle", "bubbles", "rainbow", "flame", "stars", "hearts", "neon", "snow", "pixel"]
const MAX_PARTICLES := 170
const RIBBON_MAX := 34
const RIBBON_LIFE := 0.55

enum K { SOFT, TWINKLE, BUBBLE, STAR, HEART, FLAKE, PIXEL, DROP, EMBER }

var trail_id := "goo"
var drift := Vector2(0, Tuning.SCROLL_BASE)   ## world drift (px/s); set to (0, scroll speed) every frame
var intensity := 1.0                          ## emission multiplier (e.g. 0.6 for small previews)

var _base := Color("ff7eb6")
var _cols: Array[Color] = []
var _time := 0.0
var _rng := RandomNumberGenerator.new()
var _add: Node2D

# particle pool
var _pp := PackedVector2Array()
var _pv := PackedVector2Array()
var _pl := PackedFloat32Array()   # life left
var _pm := PackedFloat32Array()   # max life
var _ps := PackedFloat32Array()   # size
var _pr := PackedFloat32Array()   # rotation
var _pw := PackedFloat32Array()   # spin / phase
var _pc := PackedColorArray()
var _pk := PackedInt32Array()
var _next := 0
var _live := 0

var _slots: Array = []
var _batch: BatchScript
var _gbatch: BatchScript
var _drawn := false                           ## something was drawn last frame (needs one clearing redraw)
var _add_drawn := false

static var prof_draw_us := 0                  ## accumulated CPU time spent building trail batches (profiling)



class Slot:
	extends RefCounted
	var pts := PackedVector2Array()
	var ages := PackedFloat32Array()
	var head := Vector2.ZERO
	var r := 40.0
	var vel := Vector2.ZERO
	var seen := 99.0
	var emit := 0.0
	var phase := 0.0


func _init() -> void:
	_rng.randomize()
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_pp.resize(MAX_PARTICLES)
	_pv.resize(MAX_PARTICLES)
	_pl.resize(MAX_PARTICLES)
	_pm.resize(MAX_PARTICLES)
	_ps.resize(MAX_PARTICLES)
	_pr.resize(MAX_PARTICLES)
	_pw.resize(MAX_PARTICLES)
	_pc.resize(MAX_PARTICLES)
	_pk.resize(MAX_PARTICLES)
	_pl.fill(0.0)
	for i in 2:
		_slots.append(Slot.new())
	_add = Node2D.new()
	_add.name = "Glow"
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_add.material = m
	_add.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_add.show_behind_parent = false
	_add.draw.connect(_draw_glow)
	add_child(_add)
	_batch = BatchScript.new()
	_gbatch = BatchScript.new()
	_resolve_colors()


func setup(p_trail_id: String, base_color: Color) -> void:
	trail_id = p_trail_id if STYLES.has(p_trail_id) else "goo"
	_base = base_color
	_resolve_colors()
	clear()


## Override the palette explicitly (Array of Color).
func set_colors(cols: Array) -> void:
	_cols.clear()
	for c in cols:
		if c is Color:
			_cols.append(c)
		elif c is String and Color.html_is_valid(c):
			_cols.append(Color(c))
	if _cols.is_empty():
		_resolve_colors()


func _resolve_colors() -> void:
	_cols.clear()
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var gd := (ml as SceneTree).root.get_node_or_null("GameData")
		if gd != null and gd.has_method("get_item"):
			var it = gd.get_item("trail", trail_id)
			if it is Dictionary and it.get("colors", []) is Array:
				for c in it.get("colors", []):
					if c is Color:
						_cols.append(c)
					elif c is String and Color.html_is_valid(c):
						_cols.append(Color(c))
	if not _cols.is_empty():
		return
	var b := _base
	var bright := Color.from_hsv(b.h, clampf(b.s * 1.1 + 0.15, 0.0, 1.0), clampf(b.v * 1.1 + 0.1, 0.0, 1.0))
	match trail_id:
		"goo":
			_cols = [b, b.lerp(Color.WHITE, 0.5)]
		"sparkle":
			_cols = [Color("ffd23f"), Color("fffdf0"), bright, Color("ff8fd8")]
		"bubbles":
			_cols = [Color("8fe3ff"), bright.lerp(Color.WHITE, 0.2), Color("c9b6ff")]
		"rainbow":
			_cols = [Color("ff5e7e"), Color("ffa24c"), Color("ffe156"), Color("5fe08a"), Color("4fc3ff"), Color("a77bff")]
		"flame":
			_cols = [Color("fff1b0"), Color("ffb23e"), Color("ff6a2b"), Color("e8302a")]
		"stars":
			_cols = [Color("ffd84a"), Color("fff1a8"), bright]
		"hearts":
			_cols = [Color("ff4f8b"), Color("ff8fb8"), Color("ffc2d8")]
		"neon":
			_cols = [bright, Color("5ffbf1"), Color("ff5fd2")]
		"snow":
			_cols = [Color.WHITE, Color("cdeeff"), Color("9fd8ff")]
		"pixel":
			_cols = [bright, b.lerp(Color.WHITE, 0.4), Color("5ffbf1"), Color("ffe156")]
		_:
			_cols = [b]


func _col(i: int) -> Color:
	return _cols[posmod(i, _cols.size())]


func _rcol() -> Color:
	return _cols[_rng.randi() % _cols.size()]


## Called every frame per blob with its centre, radius and velocity.
func feed(pos: Vector2, radius: float, velocity: Vector2, dt: float, slot: int = 0) -> void:
	slot = clampi(slot, 0, _slots.size() - 1)
	var s: Slot = _slots[slot]
	if s.seen > 0.25:
		# re-attached after a gap: start a fresh ribbon instead of bridging across the screen
		s.pts.clear()
		s.ages.clear()
	s.seen = 0.0
	s.head = pos
	s.r = radius
	s.vel = velocity
	var spacing := maxf(4.0, radius * 0.14)
	if s.pts.is_empty() or s.pts[0].distance_to(pos) > spacing:
		s.pts.insert(0, pos)
		s.ages.insert(0, 0.0)
		if s.pts.size() > RIBBON_MAX:
			s.pts.resize(RIBBON_MAX)
			s.ages.resize(RIBBON_MAX)
	var rel := velocity - drift
	var spd := rel.length()
	var qk := 1.0 if Tuning.quality >= 2 else (0.75 if Tuning.quality == 1 else 0.5)
	var rate := _rate() * intensity * qk * (0.35 + clampf(spd / 650.0, 0.0, 1.6))
	s.emit += rate * maxf(dt, 0.0)
	var guard := 0
	while s.emit >= 1.0 and guard < 12:
		s.emit -= 1.0
		guard += 1
		_emit_one(s, rel, spd)


func _rate() -> float:
	match trail_id:
		"goo":
			return 9.0
		"sparkle":
			return 40.0
		"bubbles":
			return 16.0
		"rainbow":
			return 6.0
		"flame":
			return 55.0
		"stars":
			return 22.0
		"hearts":
			return 15.0
		"neon":
			return 5.0
		"snow":
			return 26.0
		"pixel":
			return 30.0
	return 10.0


func _spawn(kind: int, pos: Vector2, vel: Vector2, life: float, size: float, col: Color, rot: float = 0.0, spin: float = 0.0) -> void:
	var i := _next
	_next = (_next + 1) % MAX_PARTICLES
	_pp[i] = pos
	_pv[i] = vel
	_pl[i] = life
	_pm[i] = life
	_ps[i] = size
	_pr[i] = rot
	_pw[i] = spin
	_pc[i] = col
	_pk[i] = kind


func _emit_one(s: Slot, rel: Vector2, spd: float) -> void:
	var back := -rel / spd if spd > 1.0 else Vector2.DOWN
	var side := Vector2(-back.y, back.x)
	var r := s.r
	var jitter := side * _rng.randf_range(-0.55, 0.55) * r
	var base := s.head + back * r * _rng.randf_range(0.35, 0.8) + jitter
	var sc := r / Tuning.BLOB_RADIUS * 1.75
	match trail_id:
		"goo":
			_spawn(K.DROP, s.head + back * r * 0.7 + side * _rng.randf_range(-0.4, 0.4) * r,
				back * _rng.randf_range(20, 70) + Vector2(0, _rng.randf_range(30, 90)), _rng.randf_range(0.5, 0.8),
				_rng.randf_range(5.0, 9.0) * sc, _col(0))
		"sparkle":
			if _rng.randf() < 0.7:
				_spawn(K.TWINKLE, base + side * _rng.randf_range(-0.3, 0.3) * r, side * _rng.randf_range(-60, 60) + back * 30.0,
					_rng.randf_range(0.45, 0.8), _rng.randf_range(12.0, 24.0) * sc, _rcol(), _rng.randf() * TAU, _rng.randf_range(-3, 3))
			else:
				_spawn(K.SOFT, base, side * _rng.randf_range(-40, 40), _rng.randf_range(0.3, 0.5), _rng.randf_range(5.0, 9.0) * sc, _rcol())
		"bubbles":
			_spawn(K.BUBBLE, base, side * _rng.randf_range(-40, 40) + Vector2(0, -_rng.randf_range(20, 60)),
				_rng.randf_range(0.8, 1.3), _rng.randf_range(8.0, 20.0) * sc, _rcol(), 0.0, _rng.randf() * TAU)
		"rainbow":
			_spawn(K.TWINKLE, s.head + back * r * 0.9 + side * _rng.randf_range(-0.6, 0.6) * r, side * _rng.randf_range(-30, 30),
				_rng.randf_range(0.35, 0.6), _rng.randf_range(10.0, 16.0) * sc, Color(1, 1, 0.95), 0.0, _rng.randf_range(-2, 2))
		"flame":
			var k := _rng.randf()
			var col := _col(0) if k < 0.3 else (_col(1) if k < 0.65 else _col(2))
			_spawn(K.EMBER if _rng.randf() < 0.12 else K.SOFT, s.head + back * r * _rng.randf_range(0.2, 0.7) + side * _rng.randf_range(-0.5, 0.5) * r,
				back * _rng.randf_range(40, 120) + side * _rng.randf_range(-40, 40) + Vector2(0, -_rng.randf_range(30, 90)),
				_rng.randf_range(0.3, 0.55), _rng.randf_range(14.0, 26.0) * sc, col, 0.0, _rng.randf() * TAU)
		"stars":
			_spawn(K.STAR, base, side * _rng.randf_range(-110, 110) + back * _rng.randf_range(20, 70), _rng.randf_range(0.55, 0.85),
				_rng.randf_range(11.0, 19.0) * sc, _rcol(), _rng.randf() * TAU, _rng.randf_range(-5, 5))
		"hearts":
			_spawn(K.HEART, base, side * _rng.randf_range(-50, 50) + Vector2(0, -_rng.randf_range(30, 80)), _rng.randf_range(0.7, 1.05),
				_rng.randf_range(18.0, 30.0) * sc, _rcol(), _rng.randf_range(-0.3, 0.3), _rng.randf() * TAU)
		"neon":
			_spawn(K.SOFT, base, side * _rng.randf_range(-30, 30), _rng.randf_range(0.25, 0.45), _rng.randf_range(4.0, 7.0) * sc, _rcol())
		"snow":
			if _rng.randf() < 0.65:
				_spawn(K.FLAKE, base, side * _rng.randf_range(-40, 40) + Vector2(0, _rng.randf_range(10, 40)), _rng.randf_range(0.9, 1.4),
					_rng.randf_range(9.0, 17.0) * sc, _rcol(), _rng.randf() * TAU, _rng.randf_range(-1.5, 1.5))
			else:
				_spawn(K.SOFT, base, side * _rng.randf_range(-30, 30) + Vector2(0, 20), _rng.randf_range(0.6, 1.0), _rng.randf_range(3.0, 6.0) * sc, Color.WHITE)
		"pixel":
			_spawn(K.PIXEL, base, side * _rng.randf_range(-50, 50) + back * _rng.randf_range(0, 40), _rng.randf_range(0.45, 0.75),
				(8.0 if _rng.randf() < 0.6 else 12.0) * maxf(sc, 0.5), _rcol())


func clear() -> void:
	for s in _slots:
		s.pts.clear()
		s.ages.clear()
		s.seen = 99.0
		s.emit = 0.0
	_pl.fill(0.0)
	queue_redraw()
	if _add != null:
		_add.queue_redraw()


func _process(delta: float) -> void:
	_time += delta
	var d := drift * delta
	for s in _slots:
		s.seen += delta
		var n: int = s.pts.size()
		var keep := n
		for i in n:
			s.pts[i] += d
			s.ages[i] += delta
			if s.ages[i] > RIBBON_LIFE and i < keep:
				keep = i
		if keep < n:
			s.pts.resize(keep)
			s.ages.resize(keep)
	_live = 0
	for i in MAX_PARTICLES:
		if _pl[i] <= 0.0:
			continue
		_live += 1
		_pl[i] -= delta
		var v := _pv[i]
		match _pk[i]:
			K.DROP:
				v.y += 260.0 * delta
				v *= exp(-1.5 * delta)
			K.SOFT, K.EMBER:
				v *= exp(-2.2 * delta)
				v.y -= 50.0 * delta
			K.BUBBLE:
				v.x += sin(_time * 5.0 + _pw[i]) * 40.0 * delta
				v *= exp(-1.0 * delta)
			K.FLAKE:
				v.x += sin(_time * 3.0 + _pr[i]) * 30.0 * delta
				v *= exp(-0.8 * delta)
			_:
				v *= exp(-2.5 * delta)
		_pv[i] = v
		_pp[i] += v * delta + d
		_pr[i] += _pw[i] * delta if _pk[i] != K.BUBBLE else 0.0
	queue_redraw()
	_add.queue_redraw()


func get_live_particles() -> int:
	return _live


# ---------------------------------------------------------------- drawing (one batch, one draw call)

func _draw() -> void:
	var t0 := Time.get_ticks_usec()
	var b := _batch
	b.begin()
	for s in _slots:
		match trail_id:
			"goo":
				_ribbon(b, s, 1.25, _col(0).darkened(0.08), 0.8, 0.0)
				_ribbon(b, s, 0.85, _col(0), 0.75, 0.0)
				_ribbon(b, s, 0.28, _col(1), 0.6, -0.3)
			"rainbow":
				var nb := _cols.size()
				for k in nb:
					var off := (float(k) - (nb - 1) * 0.5) / float(nb) * 1.5
					_ribbon(b, s, 1.5 / float(nb) * 1.08, _col(k), 0.95, off, true)
			"neon":
				_ribbon(b, s, 0.95, _neon_col(0.0), 0.35, 0.0)
				_ribbon(b, s, 0.5, _neon_col(0.0), 0.9, 0.0)
				_ribbon(b, s, 0.17, Color(1, 1, 1), 1.0, 0.0)
			"flame":
				_ribbon(b, s, 0.95, _col(2), 0.4, 0.0)
				_ribbon(b, s, 0.5, _col(1), 0.55, 0.0)
	for i in MAX_PARTICLES:
		if _pl[i] <= 0.0:
			continue
		var k := _pk[i]
		var t := 1.0 - _pl[i] / _pm[i]      # 0 -> 1 over life
		var c := _pc[i]
		var p := _pp[i]
		var sz := _ps[i]
		match k:
			K.DROP:
				var s1 := sz * (1.0 - t * 0.7)
				b.sprite_at(Art.A_DISC, p, Vector2(s1, s1 * 1.15) * 2.0, Color(c, 0.85 * (1.0 - t * t)))
				b.sprite_at(Art.A_DISC, p + Vector2(-s1 * 0.3, -s1 * 0.35), Vector2.ONE * s1 * 0.7, Color(1, 1, 1, 0.55 * (1.0 - t)))
			K.SOFT:
				var grow := 0.6 + 0.6 * sin(minf(t * 1.6, 1.0) * PI * 0.5) - t * 0.5
				b.sprite_at(Art.A_SOFT, p, Vector2.ONE * sz * 2.0 * grow, Color(c, 0.9 * (1.0 - t)))
			K.EMBER:
				b.sprite_at(Art.A_DISC, p, Vector2.ONE * 4.0, Color(_col(0), 1.0 - t))
			K.TWINKLE:
				var pulse := sin(t * PI) * (0.8 + 0.2 * sin(_time * 18.0 + _pw[i]))
				_rot_sprite(b, Art.A_TWINKLE, p, sz * pulse, _pr[i] * 0.2, Color(c, 0.95))
			K.BUBBLE:
				var pop := 1.0 + (maxf(t - 0.85, 0.0) / 0.15) * 0.5
				var a := 0.9 if t < 0.85 else (1.0 - (t - 0.85) / 0.15)
				var s2 := sz * minf(1.0, t * 6.0) * pop
				b.sprite_at(Art.A_BUBBLE, p, Vector2.ONE * s2, Color(c, a))
			K.STAR:
				var s3 := sz * (minf(1.0, t * 8.0) * (1.0 - t * t * 0.8))
				_rot_sprite(b, Art.A_STAR, p + Vector2(1.2, 1.8), s3, _pr[i], Color(0.4, 0.2, 0.0, 0.18 * (1.0 - t)))
				_rot_sprite(b, Art.A_STAR, p, s3, _pr[i], Color(c, 1.0 - t * t))
			K.HEART:
				var pop2 := minf(1.0, t * 7.0)
				var s4 := sz * (pop2 * (1.0 + 0.25 * sin(pop2 * PI))) * (1.0 - t * 0.3)
				var wob := sin(_time * 4.0 + _pw[i]) * 0.25
				_rot_sprite(b, Art.A_HEART, p + Vector2(1.0, 1.6), s4, _pr[i] + wob, Color(0.45, 0.05, 0.2, 0.2 * (1.0 - t)))
				_rot_sprite(b, Art.A_HEART, p, s4, _pr[i] + wob, Color(c, 1.0 - t * t))
				b.sprite_at(Art.A_DISC, p + Vector2(-s4 * 0.17, -s4 * 0.12).rotated(_pr[i] + wob), Vector2.ONE * s4 * 0.18, Color(1, 1, 1, 0.75 * (1.0 - t)))
			K.FLAKE:
				var s5 := sz * minf(1.0, t * 5.0)
				_rot_sprite(b, Art.A_FLAKE, p + Vector2(1.0, 1.5), s5, _pr[i], Color(0.2, 0.35, 0.6, 0.28 * (1.0 - t * t)))
				_rot_sprite(b, Art.A_FLAKE, p, s5, _pr[i], Color(c, 0.95 * (1.0 - t * t)))
			K.PIXEL:
				var g := 6.0
				var q := (p / g).floor() * g
				var steps := 1.0 - floorf(t * 4.0) / 4.0
				var e := sz * (1.0 if t < 0.5 else 0.75)
				var o := q - Vector2(e, e) * 0.5
				b.quad(o, o + Vector2(e, 0), o + Vector2(e, e), o + Vector2(0, e), Color(c, steps))
				var e2 := e * 0.4
				b.quad(o, o + Vector2(e2, 0), o + Vector2(e2, e2), o + Vector2(0, e2), Color(1, 1, 1, steps * 0.45))
	b.flush(get_canvas_item())
	prof_draw_us += Time.get_ticks_usec() - t0


func _rot_sprite(b: BatchScript, kind: int, p: Vector2, size: float, rot: float, col: Color) -> void:
	var h := size * 0.5
	var hx := Vector2(cos(rot), sin(rot)) * h
	b.sprite(kind, p, hx, Vector2(-hx.y, hx.x), col)


func _glow_enabled() -> bool:
	return Tuning.quality > 0 and (trail_id == "sparkle" or trail_id == "flame" or trail_id == "neon" or trail_id == "rainbow")


func _draw_glow() -> void:
	if not _glow_enabled():
		return
	_add_drawn = true
	var t0 := Time.get_ticks_usec()
	var b := _gbatch
	b.begin()
	var qa := 1.0 if Tuning.quality >= 2 else 0.75
	for s in _slots:
		match trail_id:
			"neon":
				_ribbon(b, s, 1.8, _neon_col(0.0), 0.3 * qa, 0.0)
			"flame":
				_ribbon(b, s, 1.0, _col(2), 0.14 * qa, 0.0)
	for i in MAX_PARTICLES:
		if _pl[i] <= 0.0:
			continue
		var k := _pk[i]
		if k != K.TWINKLE and k != K.SOFT and k != K.EMBER:
			continue
		var t := 1.0 - _pl[i] / _pm[i]
		var c := _pc[i]
		var sz := _ps[i] * (1.6 if k == K.TWINKLE else 1.3)
		var a := (1.0 - t) * (0.24 if k != K.EMBER else 0.45) * qa
		if trail_id == "flame":
			a *= 0.6
		b.sprite_at(Art.A_SOFT, _pp[i], Vector2(sz, sz) * 2.0, Color(c, a))
	b.flush(_add.get_canvas_item())
	prof_draw_us += Time.get_ticks_usec() - t0


func _neon_col(off: float) -> Color:
	var n := _cols.size()
	var x := fposmod(_time * 0.6 + off, float(n))
	var i := int(x)
	return _col(i).lerp(_col(i + 1), x - float(i))


## Tapered ribbon along the slot history into the batch. width_k = fraction of blob radius; offset_k shifts it sideways.
func _ribbon(b: BatchScript, s: Slot, width_k: float, col: Color, alpha: float, offset_k: float, wave: bool = false) -> void:
	var n: int = s.pts.size()
	var attached := s.seen < 0.12
	var count := n + (1 if attached else 0)
	if count < 2:
		return
	b.need(count * 2, (count - 1) * 6)
	var bp := b.pts
	var bc := b.cols
	var bu := b.uvs
	var wh := b.white
	var v0 := b.nv
	var r := s.r
	var prev_nrm := Vector2.ZERO
	var spts := s.pts
	var sag := s.ages
	var fc := float(count)
	for k in count:
		var p: Vector2
		var age: float
		var q_prev: Vector2
		var q_next: Vector2
		if attached:
			p = s.head if k == 0 else spts[k - 1]
			age = 0.0 if k == 0 else sag[k - 1]
			q_prev = s.head if k <= 1 else spts[k - 2]
			q_next = spts[mini(k, n - 1)]
		else:
			p = spts[k]
			age = sag[k]
			q_prev = spts[maxi(k - 1, 0)]
			q_next = spts[mini(k + 1, n - 1)]
		var dir := q_prev - q_next
		var dl := dir.length()
		var nrm := Vector2(-dir.y, dir.x) / dl if dl > 0.1 else prev_nrm
		if nrm == Vector2.ZERO:
			nrm = Vector2.RIGHT
		prev_nrm = nrm
		var u := clampf(age / RIBBON_LIFE, 0.0, 1.0)
		var taper := pow(1.0 - u, 0.8) * (1.0 - 0.35 * float(k) / fc)
		var w := r * width_k * 0.5 * taper
		var center := p + nrm * (r * offset_k * 0.5 * taper)
		if wave:
			center += nrm * sin(_time * 10.0 - float(k) * 0.7) * r * 0.06 * u
		var c := Color(col.r, col.g, col.b, col.a * alpha * (1.0 - u * u))
		var v := v0 + k * 2
		bp[v] = center + nrm * w
		bp[v + 1] = center - nrm * w
		bc[v] = c
		bc[v + 1] = c
		bu[v] = wh
		bu[v + 1] = wh
	var bi := b.idx
	var w2 := b.ni
	for k in count - 1:
		var a := v0 + k * 2
		bi[w2] = a
		bi[w2 + 1] = a + 1
		bi[w2 + 2] = a + 2
		bi[w2 + 3] = a + 1
		bi[w2 + 4] = a + 3
		bi[w2 + 5] = a + 2
		w2 += 6
	b.nv = v0 + count * 2
	b.ni = w2
