extends Node2D
## Ambient theme particles (sprinkles, bubbles, neon motes, ocean bubbles+plankton, stars + shooting stars,
## fireflies + falling leaves, sparkles, dust motes, snow, embers) + speed streaks (+ golden fever streaks).
## Every sprite comes from the shared FX atlas: this node (normal blend) is one batched draw call and the
## additive "Glow" child another. Fixed pool (<= 68 particles + 12 streaks), scaled by Tuning.quality
## (0: ~40 % and no soft halos).

const U := preload("res://scripts/fx/fx_util.gd")
const B := preload("res://scripts/fx/atlas_baker.gd")

const BASE_COUNT := {
	"sprinkles": 34, "bubbles": 16, "neon": 34, "ocean": 40, "stars": 26,
	"fireflies": 26, "sparkles": 30, "dust": 44, "snow": 64, "embers": 44,
}
const MAX_STREAKS := 12
const LEAF_GREENS := [Color("6fbf4a"), Color("3f8f3a"), Color("9ad65a"), Color("2f7a45")]
const FEVER_GOLD := Color(1.0, 0.86, 0.4)

var kind := "sprinkles"
var area := Rect2(0, 0, 720, 1280)
var size_scale := 1.0          ## particle size multiplier (previews use < 1)
var density := 1.0             ## count multiplier
var colors: Array = [Color.WHITE]
var speed01 := 0.0             ## 0..1 world speed -> streaks
var streaks_enabled := true
var pulse := 0.0               ## 0..1 beat pulse (set by GameBackground): particles breathe
var fever := 0.0               ## 0..1 fever amount: golden speed streaks

var _n := 0
var _pos := PackedVector2Array()
var _vel := PackedVector2Array()
var _size := PackedFloat32Array()
var _life := PackedFloat32Array()
var _max := PackedFloat32Array()
var _phase := PackedFloat32Array()
var _depth := PackedFloat32Array()
var _rot := PackedFloat32Array()
var _spin := PackedFloat32Array()
var _sub := PackedInt32Array()
var _ci := PackedInt32Array()

var _st_pos := PackedVector2Array()
var _st_len := PackedFloat32Array()
var _st_spd := PackedFloat32Array()
var _st_alpha := 0.0

# shooting star (galaxy)
var _shoot_t := 2.0
var _shoot_pos := Vector2.ZERO
var _shoot_vel := Vector2.ZERO
var _shoot_life := 0.0

var _t := 0.0
var _rng := RandomNumberGenerator.new()
var _glow: Node2D
var _built := false
var _quality := -1


func _init() -> void:
	_rng.seed = 1337
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_glow = Node2D.new()
	_glow.name = "Glow"
	_glow.material = U.add_material()
	_glow.draw.connect(_draw_glow)
	add_child(_glow)


func _ready() -> void:
	U.ensure_atlas(self)


## (Re)build the pool for a theme.
func configure(p_kind: String, p_colors: Array, p_area: Rect2, p_size_scale: float = 1.0, p_density: float = 1.0) -> void:
	kind = p_kind if BASE_COUNT.has(p_kind) else "sprinkles"
	colors = p_colors if not p_colors.is_empty() else [Color.WHITE]
	area = p_area
	size_scale = p_size_scale
	density = p_density
	_quality = Tuning.quality
	var ratio := (area.size.x * area.size.y) / (720.0 * 1280.0)
	_n = clampi(int(round(float(BASE_COUNT[kind]) * density * U.qmul() * clampf(ratio * 2.0, 0.22, 1.0))), 4, 68)
	_pos.resize(_n)
	_vel.resize(_n)
	_size.resize(_n)
	_life.resize(_n)
	_max.resize(_n)
	_phase.resize(_n)
	_depth.resize(_n)
	_rot.resize(_n)
	_spin.resize(_n)
	_sub.resize(_n)
	_ci.resize(_n)
	for i in _n:
		_spawn(i, true)
	_st_pos.resize(MAX_STREAKS)
	_st_len.resize(MAX_STREAKS)
	_st_spd.resize(MAX_STREAKS)
	for i in MAX_STREAKS:
		_spawn_streak(i, true)
	_shoot_t = _rng.randf_range(1.0, 3.0)
	_shoot_life = 0.0
	_built = true
	queue_redraw()
	_glow.queue_redraw()


func set_area(p_area: Rect2) -> void:
	if p_area == area:
		return
	var old := area
	area = p_area
	if not _built:
		return
	# remap positions so the field keeps covering the new rect
	for i in _n:
		var rel := (_pos[i] - old.position) / old.size.max(Vector2.ONE)
		_pos[i] = area.position + rel * area.size


## World scrolled by dpx pixels (downwards): nearer particles drift more (parallax).
func apply_scroll(dpx: float) -> void:
	if absf(dpx) > 400.0:
		return
	for i in _n:
		_pos[i].y += dpx * (0.06 + 0.3 * _depth[i])


func particle_count() -> int:
	return _n


func _rand_col() -> int:
	return _rng.randi_range(0, colors.size() - 1)


func _spawn(i: int, initial: bool) -> void:
	var r := _rng
	var x := r.randf_range(area.position.x, area.end.x)
	var y := r.randf_range(area.position.y, area.end.y)
	var top := area.position.y - 30.0 * size_scale
	var bottom := area.end.y + 30.0 * size_scale
	var z := r.randf()
	_depth[i] = z
	_phase[i] = r.randf() * TAU
	_rot[i] = r.randf() * TAU
	_spin[i] = r.randf_range(-2.0, 2.0)
	_sub[i] = 0
	_ci[i] = _rand_col()
	_life[i] = 1.0
	_max[i] = 1.0
	var s := size_scale
	match kind:
		"sprinkles":
			_size[i] = lerpf(7.0, 15.0, z) * s
			_vel[i] = Vector2(r.randf_range(-12, 12), lerpf(22.0, 60.0, z)) * s
			_spin[i] = r.randf_range(-1.6, 1.6)
			if not initial:
				y = top
		"bubbles":
			_size[i] = lerpf(7.0, 24.0, z * z) * s
			_vel[i] = Vector2(0, -lerpf(18.0, 55.0, z)) * s
			if not initial:
				y = bottom
		"neon":
			_size[i] = lerpf(2.0, 5.0, z) * s
			_vel[i] = Vector2(r.randf_range(-6, 6), -lerpf(10.0, 40.0, z)) * s
			_sub[i] = 1 if r.randf() < 0.25 else 0
			if not initial:
				y = bottom
		"ocean":
			if i % 5 < 2:
				_sub[i] = 0
				_size[i] = lerpf(3.0, 9.0, z) * s
				_vel[i] = Vector2(0, -lerpf(30.0, 90.0, z)) * s
				if not initial:
					y = bottom
			else:
				_sub[i] = 1
				_size[i] = lerpf(1.2, 3.2, z) * s
				_vel[i] = Vector2(r.randf_range(-8, 8), r.randf_range(-8, 6)) * s
		"stars":
			_size[i] = lerpf(3.0, 9.0, z * z) * s
			_vel[i] = Vector2(r.randf_range(-3, 3), lerpf(2.0, 10.0, z)) * s
		"fireflies":
			if i % 8 < 3:
				_sub[i] = 1
				_size[i] = lerpf(12.0, 24.0, z) * s
				_vel[i] = Vector2(r.randf_range(-15, 15), lerpf(26.0, 60.0, z)) * s
				_ci[i] = r.randi_range(0, LEAF_GREENS.size() - 1)
				if not initial:
					y = top
			else:
				_sub[i] = 0
				_size[i] = lerpf(2.5, 5.0, z) * s
				_vel[i] = Vector2(r.randf_range(-14, 14), r.randf_range(-14, 8)) * s
		"sparkles":
			_size[i] = lerpf(5.0, 14.0, z * z) * s
			_vel[i] = Vector2(r.randf_range(-4, 4), r.randf_range(-6, 2)) * s
			_max[i] = r.randf_range(1.2, 2.8)
			_life[i] = _max[i] * (r.randf() if initial else 1.0)
		"dust":
			_size[i] = lerpf(1.5, 4.5, z) * s
			_vel[i] = Vector2(r.randf_range(-10, 14), -lerpf(4.0, 18.0, z)) * s
		"snow":
			_size[i] = lerpf(1.4, 4.4, z * z) * s
			_vel[i] = Vector2(r.randf_range(-10, 10), lerpf(30.0, 95.0, z)) * s
			if not initial:
				y = top
		"embers":
			_size[i] = lerpf(1.6, 4.2, z) * s
			_vel[i] = Vector2(r.randf_range(-12, 12), -lerpf(50.0, 150.0, z)) * s
			_max[i] = r.randf_range(2.0, 4.5)
			_life[i] = _max[i] * (r.randf() if initial else 1.0)
			if not initial:
				y = bottom - r.randf() * area.size.y * 0.3
	_pos[i] = Vector2(x, y)


func _spawn_streak(i: int, initial: bool) -> void:
	var x := _rng.randf_range(area.position.x, area.end.x)
	var len := _rng.randf_range(90.0, 260.0) * size_scale
	var y := _rng.randf_range(area.position.y, area.end.y) if initial else area.position.y - _rng.randf_range(0.0, area.size.y * 0.6)
	_st_pos[i] = Vector2(x, y)
	_st_len[i] = len
	_st_spd[i] = _rng.randf_range(1100.0, 1900.0) * size_scale


func _process(frame_delta: float) -> void:
	if not _built:
		return
	if Tuning.quality != _quality:
		configure(kind, colors, area, size_scale, density)
	var delta := minf(frame_delta, 0.05)
	_t += delta
	var top := area.position.y - 40.0 * size_scale
	var bottom := area.end.y + 40.0 * size_scale
	var h := bottom - top
	var ss := size_scale
	for i in _n:
		var p := _pos[i]
		var ph := _phase[i]
		match kind:
			"sprinkles", "snow":
				p.x += sin(_t * 0.9 + ph) * 14.0 * ss * delta
			"bubbles":
				p.x += sin(_t * 1.4 + ph) * 18.0 * ss * delta
			"ocean":
				if _sub[i] == 0:
					p.x += sin(_t * 3.0 + ph) * 22.0 * ss * delta
				else:
					p += Vector2(sin(_t * 0.7 + ph), cos(_t * 0.5 + ph * 1.3)) * 6.0 * ss * delta
			"fireflies":
				if _sub[i] == 1:
					p.x += sin(_t * 1.3 + ph) * 40.0 * ss * delta
				else:
					p += Vector2(sin(_t * 0.8 + ph), cos(_t * 1.1 + ph * 0.7)) * 22.0 * ss * delta
			"dust":
				p.x += sin(_t * 0.5 + ph) * 8.0 * ss * delta
			"embers":
				p.x += sin(_t * 2.3 + ph) * 26.0 * ss * delta
		p += _vel[i] * delta
		_rot[i] += _spin[i] * delta
		if kind == "sparkles" or kind == "embers":
			_life[i] -= delta
			if _life[i] <= 0.0:
				_spawn(i, false)
				if kind == "sparkles":
					_pos[i] = Vector2(_rng.randf_range(area.position.x, area.end.x), _rng.randf_range(area.position.y, area.end.y))
				continue
		if p.y > bottom:
			p.y -= h
			p.x = _rng.randf_range(area.position.x, area.end.x)
		elif p.y < top:
			p.y += h
			p.x = _rng.randf_range(area.position.x, area.end.x)
		if p.x < area.position.x - 30.0:
			p.x += area.size.x + 60.0
		elif p.x > area.end.x + 30.0:
			p.x -= area.size.x + 60.0
		_pos[i] = p
	# streaks (speed) — always on during fever
	var target := smoothstep(0.55, 1.0, speed01) if streaks_enabled else 0.0
	target = maxf(target, fever)
	_st_alpha = move_toward(_st_alpha, target, delta * 1.5)
	if _st_alpha > 0.0:
		var boost := 0.6 + 0.4 * maxf(speed01, fever)
		for i in MAX_STREAKS:
			_st_pos[i].y += _st_spd[i] * boost * delta
			if _st_pos[i].y - _st_len[i] > area.end.y:
				_spawn_streak(i, false)
	# shooting star
	if kind == "stars":
		if _shoot_life > 0.0:
			_shoot_life -= delta
			_shoot_pos += _shoot_vel * delta
		else:
			_shoot_t -= delta
			if _shoot_t <= 0.0:
				_shoot_t = _rng.randf_range(3.0, 6.5)
				_shoot_life = 0.9
				var right := _rng.randf() < 0.5
				_shoot_pos = Vector2(area.position.x + area.size.x * (_rng.randf_range(0.55, 1.0) if right else _rng.randf_range(0.0, 0.45)), area.position.y + area.size.y * _rng.randf_range(0.03, 0.35))
				_shoot_vel = Vector2(-1.0 if right else 1.0, 0.45).normalized() * _rng.randf_range(650.0, 900.0) * size_scale
	queue_redraw()
	_glow.queue_redraw()


func _col(i: int) -> Color:
	return colors[_ci[i] % colors.size()]


func _draw() -> void:
	var tex := U.atlas()
	if not _built or tex == null:
		return
	var s := size_scale
	var pk := 1.0 + 0.14 * pulse
	match kind:
		"sprinkles":
			for i in _n:
				var c := _col(i)
				c.a = lerpf(0.45, 0.9, _depth[i])
				var hs := _size[i] * 0.62 * pk
				U.spr_xf(self, tex, B.CAPSULE, _pos[i], _rot[i], hs, hs, c)
		"bubbles":
			for i in _n:
				var a := lerpf(0.4, 0.85, _depth[i])
				var hue := fposmod(_phase[i] * 0.16 + _t * 0.05, 1.0)
				U.spr(self, tex, B.BUBBLE, _pos[i], _size[i] * pk, Color.from_hsv(hue, 0.22, 1.0, a))
		"ocean":
			for i in _n:
				if _sub[i] == 0:
					U.spr(self, tex, B.BUBBLE, _pos[i], _size[i] * pk, Color(0.85, 1.0, 1.0, lerpf(0.3, 0.7, _depth[i])))
		"fireflies":
			for i in _n:
				if _sub[i] == 1:
					var c: Color = LEAF_GREENS[_ci[i] % LEAF_GREENS.size()]
					c.a = lerpf(0.65, 0.95, _depth[i])
					var sz := _size[i] * 0.5
					var rot := _rot[i] * 0.6 + sin(_t * 1.3 + _phase[i]) * 0.6
					# fake 3D flutter: squash the leaf width
					var flip := 0.35 + 0.65 * absf(sin(_t * 1.7 + _phase[i]))
					U.spr_xf(self, tex, B.LEAF, _pos[i], rot, sz, sz * flip, c)
		"snow":
			for i in _n:
				U.spr(self, tex, B.DISC, _pos[i], _size[i] * pk, Color(1, 1, 1, lerpf(0.45, 0.95, _depth[i])))
		"sparkles":
			for i in _n:
				var k := 1.0 - _life[i] / _max[i]
				var tw := sin(k * PI)
				var c := _col(i)
				c.a = tw * lerpf(0.55, 1.0, _depth[i])
				var sz := _size[i] * (0.4 + 0.6 * tw) * pk
				U.spr_xf(self, tex, B.SPARKLE, _pos[i], _rot[i] * 0.2, sz, sz, c)
		"stars":
			for i in _n:
				var tw := 0.55 + 0.45 * sin(_t * (1.2 + _depth[i] * 2.0) + _phase[i])
				var c := _col(i)
				c.a = tw * lerpf(0.5, 1.0, _depth[i])
				U.spr(self, tex, B.SPARKLE, _pos[i], _size[i] * (0.6 + 0.4 * tw) * pk, c)
			if _shoot_life > 0.0:
				var k := clampf(_shoot_life / 0.9, 0.0, 1.0)
				var a := sin(k * PI)
				var tl := 120.0 * s
				U.spr_xf(self, tex, B.TAIL, _shoot_pos - _shoot_vel.normalized() * tl * 0.8, _shoot_vel.angle(), tl, 9.0 * s, Color(1, 1, 1, a))


func _draw_glow() -> void:
	var tex := U.atlas()
	if not _built or tex == null:
		return
	var s := size_scale
	var pk := 1.0 + 0.2 * pulse
	match kind:
		"neon":
			for i in _n:
				var f := 0.6 + 0.4 * sin(_t * 5.0 + _phase[i] * 3.0)
				var c := _col(i)
				c.a = f * lerpf(0.35, 0.8, _depth[i])
				var r := _size[i] * pk
				_halo(tex, _pos[i], r * 5.0, Color(c, c.a * 0.55))
				if _sub[i] == 1:
					U.spr_xf(_glow, tex, B.STREAK, _pos[i], 0.0, r * 2.4, r * 0.9, c)
					U.spr_xf(_glow, tex, B.STREAK, _pos[i], PI * 0.5, r * 2.4, r * 0.9, c)
				else:
					U.spr(_glow, tex, B.DISC, _pos[i], r * 0.55, c)
		"ocean":
			for i in _n:
				if _sub[i] == 1:
					var f := 0.55 + 0.45 * sin(_t * 2.0 + _phase[i] * 5.0)
					var c := _col(i)
					_halo(tex, _pos[i], _size[i] * 5.0 * pk, Color(c, 0.35 * f * lerpf(0.4, 1.0, _depth[i])))
					U.spr(_glow, tex, B.DISC, _pos[i], _size[i] * 0.5, Color(c, 0.7 * f))
		"stars":
			for i in _n:
				if _depth[i] > 0.55:
					var tw := 0.55 + 0.45 * sin(_t * (1.2 + _depth[i] * 2.0) + _phase[i])
					_halo(tex, _pos[i], _size[i] * 2.6 * pk, Color(_col(i), 0.25 * tw))
			if _shoot_life > 0.0:
				var a := sin(clampf(_shoot_life / 0.9, 0.0, 1.0) * PI)
				_halo(tex, _shoot_pos, 26.0 * s, Color(0.8, 0.9, 1.0, 0.7 * a))
		"fireflies":
			for i in _n:
				if _sub[i] == 0:
					var f := pow(0.5 + 0.5 * sin(_t * (1.5 + _depth[i]) + _phase[i] * 4.0), 2.0)
					var c := _col(i)
					_halo(tex, _pos[i], _size[i] * 7.0 * pk, Color(c, 0.55 * f))
					U.spr(_glow, tex, B.DISC, _pos[i], _size[i] * 0.45, Color(c.lightened(0.4), 0.5 + 0.5 * f))
		"sparkles":
			for i in _n:
				var k := 1.0 - _life[i] / _max[i]
				var tw := sin(k * PI)
				_halo(tex, _pos[i], _size[i] * 2.4 * (0.5 + 0.5 * tw) * pk, Color(_col(i), 0.45 * tw))
		"dust":
			for i in _n:
				var f := 0.5 + 0.5 * sin(_t * 1.1 + _phase[i] * 2.0)
				var c := _col(i)
				_halo(tex, _pos[i], _size[i] * 4.5 * pk, Color(c, (0.18 + 0.3 * f) * lerpf(0.5, 1.0, _depth[i])))
				U.spr(_glow, tex, B.DISC, _pos[i], _size[i] * 0.45, Color(c, 0.35 + 0.35 * f))
		"snow":
			for i in _n:
				if _depth[i] > 0.7:
					_halo(tex, _pos[i], _size[i] * 4.0 * pk, Color(0.8, 0.95, 1.0, 0.18))
		"embers":
			for i in _n:
				var k := clampf(_life[i] / _max[i], 0.0, 1.0)
				var fl := 0.65 + 0.35 * sin(_t * 13.0 + _phase[i] * 7.0)
				var c := _col(i)
				var r := _size[i] * (0.4 + 0.6 * k) * pk
				var a := smoothstep(0.0, 0.25, k) * fl
				_halo(tex, _pos[i], r * 6.0, Color(c, 0.45 * a))
				var v := _vel[i]
				U.spr_xf(_glow, tex, B.STREAK, _pos[i] - v.normalized() * r * 1.5, v.angle(), r * 2.4, maxf(r * 1.1, 1.5), Color(c, 0.7 * a))
				U.spr(_glow, tex, B.DISC, _pos[i], r * 0.6, Color(1.0, 0.92, 0.7, a))
	# speed streaks (all themes); golden during fever
	if _st_alpha > 0.01:
		var sc := Color(1, 1, 1).lerp(FEVER_GOLD, fever)
		sc.a = (0.22 + 0.18 * fever) * _st_alpha
		var w := (5.0 + 3.0 * fever) * s
		for i in MAX_STREAKS:
			var len := _st_len[i] * (0.7 + 0.6 * maxf(speed01, fever))
			U.spr_xf(_glow, tex, B.STREAK, _st_pos[i] - Vector2(0, len * 0.5), PI * 0.5, len * 0.5, w, sc)


## Soft additive halo; skipped at Tuning.quality 0 (cores still draw so glowing themes stay alive).
func _halo(tex: Texture2D, p: Vector2, r: float, c: Color) -> void:
	if _quality > 0:
		U.spr(_glow, tex, B.GLOW, p, r, c)
