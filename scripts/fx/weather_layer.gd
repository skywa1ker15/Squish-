extends Node2D
## Weather for GameBackground: rain, snow, embers, bubbles, leaves, fireflies, fog (+ shader fog banks),
## stardust. One fixed particle pool drawn from the shared FX atlas: this node (normal blend) + the additive
## "Glow" child = at most 2 batched draw calls; hidden (0 calls) when clear. Counts scale with
## Tuning.quality (0: ~40 % and no soft halos). A slowly gusting wind slants rain, pushes snow / leaves / fog;
## world scroll adds parallax by depth. Changing weather fades the old one out, then the new one in.

const U := preload("res://scripts/fx/fx_util.gd")
const B := preload("res://scripts/fx/atlas_baker.gd")

const KINDS := ["rain", "snow", "embers", "bubbles", "leaves", "fireflies", "fog", "stardust"]
const BASE_COUNT := {"rain": 96, "snow": 72, "embers": 48, "bubbles": 26, "leaves": 22, "fireflies": 30, "fog": 7, "stardust": 46}
const MAX_N := 96
const FADE_SPEED := 1.6
const LEAF_COLS := [Color("e8a33a"), Color("d8642a"), Color("f2cf4a"), Color("8fbf4a"), Color("c94a3a")]
const EMBER_COLS := [Color("ffb02e"), Color("ff6a1a"), Color("ffe07a")]
const FIREFLY_COLS := [Color("f4ff8a"), Color("d8ff6a"), Color("fff3a0")]

var kind := ""                 ## weather currently drawn
var area := Rect2(0, 0, 720, 1280)
var wind := 0.0                ## -1..1 smoothed wind
var speed01 := 0.0             ## world speed (rain / snow streak a bit more)
var tint := Color.WHITE:       ## variant sprite tint (set by GameBackground)
	set(v):
		tint = v
		modulate = Color(v, 1.0)

var _target := ""
var _alpha := 0.0              ## fade of the current weather (0..1)
var _wind_target := 0.0
var _gust_t := 2.0
var _accent: Array = [Color.WHITE]

var _n := 0
var _p := PackedVector2Array()
var _v := PackedVector2Array()
var _sz := PackedFloat32Array()
var _ph := PackedFloat32Array()
var _rot := PackedFloat32Array()
var _spin := PackedFloat32Array()
var _z := PackedFloat32Array()
var _life := PackedFloat32Array()
var _max := PackedFloat32Array()
var _col := PackedColorArray()

var _t := 0.0
var _rng := RandomNumberGenerator.new()
var _glow: Node2D
var _quality := -1


func _init() -> void:
	_rng.seed = 9091
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_glow = Node2D.new()
	_glow.name = "Glow"
	_glow.material = U.add_material()
	_glow.draw.connect(_draw_glow)
	add_child(_glow)
	_p.resize(MAX_N)
	_v.resize(MAX_N)
	_sz.resize(MAX_N)
	_ph.resize(MAX_N)
	_rot.resize(MAX_N)
	_spin.resize(MAX_N)
	_z.resize(MAX_N)
	_life.resize(MAX_N)
	_max.resize(MAX_N)
	_col.resize(MAX_N)
	visible = false


func _ready() -> void:
	U.ensure_atlas(self)


func set_area(p_area: Rect2) -> void:
	if p_area == area:
		return
	var old := area
	area = p_area
	for i in _n:
		var rel := (_p[i] - old.position) / old.size.max(Vector2.ONE)
		_p[i] = area.position + rel * area.size


## Theme accent colours (stardust / bubbles pick them up).
func set_theme_colors(st: Dictionary) -> void:
	var a: Array = st.get("ambient_colors", [])
	_accent = a.duplicate() if not a.is_empty() else [Color.WHITE]


func set_weather(id: String) -> void:
	var nid := id if KINDS.has(id) else ""
	_target = nid
	if kind == "" and nid != "":
		_configure(nid)
		_alpha = 0.0
	visible = kind != "" or nid != ""


## The weather being faded toward (what the game asked for).
func target_kind() -> String:
	return _target


## 0..1 fade of the current weather.
func fade() -> float:
	return _alpha


func particle_count() -> int:
	return _n if kind != "" else 0


## Fog amount for the background shader (fades with the layer).
func fog_amount() -> float:
	return _alpha if kind == "fog" else 0.0


func apply_scroll(dpx: float) -> void:
	if kind == "" or absf(dpx) > 400.0:
		return
	var f := 0.05 if kind == "fog" else 0.35
	for i in _n:
		_p[i].y += dpx * (0.05 + f * _z[i])


func _configure(id: String) -> void:
	kind = id
	_quality = Tuning.quality
	var base: int = BASE_COUNT.get(id, 0)
	_n = clampi(int(round(float(base) * U.qmul())), 3 if id == "fog" else 8, MAX_N)
	for i in _n:
		_spawn(i, true)


func _spawn(i: int, initial: bool) -> void:
	var r := _rng
	var x := r.randf_range(area.position.x - 40.0, area.end.x + 40.0)
	var y := r.randf_range(area.position.y, area.end.y)
	var top := area.position.y - 40.0
	var bottom := area.end.y + 40.0
	var z := r.randf()
	_z[i] = z
	_ph[i] = r.randf() * TAU
	_rot[i] = r.randf() * TAU
	_spin[i] = r.randf_range(-2.0, 2.0)
	_life[i] = 1.0
	_max[i] = 1.0
	match kind:
		"rain":
			_sz[i] = lerpf(1.2, 2.4, z)
			_v[i] = Vector2(0.0, lerpf(900.0, 1500.0, z))
			_col[i] = Color(0.85, 0.93, 1.0, lerpf(0.26, 0.55, z))
			if not initial:
				y = top - r.randf() * 200.0
		"snow":
			_sz[i] = lerpf(2.0, 6.5, z * z)
			_v[i] = Vector2(r.randf_range(-10.0, 10.0), lerpf(40.0, 120.0, z))
			_col[i] = Color(1, 1, 1, lerpf(0.45, 0.95, z))
			if not initial:
				y = top
		"embers":
			_sz[i] = lerpf(1.6, 4.0, z)
			_v[i] = Vector2(r.randf_range(-20.0, 20.0), -lerpf(60.0, 170.0, z))
			_col[i] = EMBER_COLS[i % EMBER_COLS.size()]
			_max[i] = r.randf_range(2.0, 4.5)
			_life[i] = _max[i] * (r.randf() if initial else 1.0)
			if not initial:
				y = bottom - r.randf() * area.size.y * 0.35
		"bubbles":
			_sz[i] = lerpf(6.0, 20.0, z * z)
			_v[i] = Vector2(0.0, -lerpf(30.0, 90.0, z))
			_col[i] = Color.from_hsv(r.randf(), 0.18, 1.0, lerpf(0.35, 0.8, z))
			if not initial:
				y = bottom
		"leaves":
			_sz[i] = lerpf(9.0, 18.0, z)
			_v[i] = Vector2(r.randf_range(-20.0, 20.0), lerpf(50.0, 110.0, z))
			_col[i] = LEAF_COLS[i % LEAF_COLS.size()]
			_col[i].a = lerpf(0.65, 0.95, z)
			_spin[i] = r.randf_range(-2.5, 2.5)
			if not initial:
				y = top
		"fireflies":
			_sz[i] = lerpf(2.5, 4.5, z)
			_v[i] = Vector2(r.randf_range(-16.0, 16.0), r.randf_range(-16.0, 10.0))
			_col[i] = FIREFLY_COLS[i % FIREFLY_COLS.size()]
		"fog":
			_sz[i] = lerpf(150.0, 240.0, z)
			_v[i] = Vector2(r.randf_range(8.0, 22.0) * (1.0 if r.randf() < 0.5 else -1.0), r.randf_range(-3.0, 3.0))
			_col[i] = Color(1, 1, 1, lerpf(0.07, 0.12, z))
			y = r.randf_range(area.position.y + area.size.y * 0.25, area.end.y)
		"stardust":
			_sz[i] = lerpf(3.0, 8.0, z * z)
			_v[i] = Vector2(r.randf_range(10.0, 26.0), r.randf_range(14.0, 34.0))
			_col[i] = _accent[i % _accent.size()] if i % 3 != 0 else Color.WHITE
			_max[i] = r.randf_range(1.6, 3.4)
			_life[i] = _max[i] * (r.randf() if initial else 1.0)
	_p[i] = Vector2(x, y)


func _process(frame_delta: float) -> void:
	var delta := minf(frame_delta, 0.05)
	_t += delta
	# gusting wind: a new target every few seconds, smoothed
	_gust_t -= delta
	if _gust_t <= 0.0:
		_gust_t = _rng.randf_range(2.5, 6.0)
		_wind_target = _rng.randf_range(-0.7, 0.7) if _rng.randf() < 0.75 else _rng.randf_range(-1.0, 1.0)
	wind = move_toward(wind, _wind_target, delta * 0.35)
	if kind == "" and _target == "":
		visible = false
		return
	# fade: out toward a different target, in toward the current one
	if _target != kind:
		_alpha = maxf(_alpha - delta * FADE_SPEED, 0.0)
		if _alpha <= 0.0:
			if _target == "":
				kind = ""
				_n = 0
				visible = false
				queue_redraw()
				_glow.queue_redraw()
				return
			_configure(_target)
	else:
		_alpha = minf(_alpha + delta * FADE_SPEED * 0.7, 1.0)
	if Tuning.quality != _quality and kind != "":
		_configure(kind)
	_step(delta)
	queue_redraw()
	_glow.queue_redraw()


func _step(delta: float) -> void:
	var top := area.position.y - 60.0
	var bottom := area.end.y + 60.0
	var h := bottom - top
	var w := wind
	var spd := 1.0 + 0.6 * speed01
	for i in _n:
		var p := _p[i]
		var ph := _ph[i]
		var v := _v[i]
		match kind:
			"rain":
				p += Vector2(w * 260.0 * (0.6 + 0.4 * _z[i]), v.y * spd) * delta
			"snow":
				p += Vector2(v.x + w * 70.0 * (0.5 + _z[i]) + sin(_t * 1.1 + ph) * 18.0, v.y * spd) * delta
			"leaves":
				p += Vector2(v.x + w * 110.0 * (0.5 + _z[i]) + sin(_t * 1.4 + ph) * 40.0, v.y + sin(_t * 2.2 + ph) * 25.0) * delta
				_rot[i] += (_spin[i] + w * 1.5) * delta
			"bubbles":
				p += Vector2(sin(_t * 1.5 + ph) * 22.0 + w * 30.0, v.y) * delta
			"embers":
				p += Vector2(v.x + sin(_t * 2.3 + ph) * 26.0 + w * 60.0, v.y) * delta
			"fireflies":
				p += (Vector2(sin(_t * 0.8 + ph), cos(_t * 1.1 + ph * 0.7)) * 24.0 + Vector2(w * 14.0, 0.0)) * delta
			"fog":
				p += Vector2(v.x + w * 40.0, v.y) * delta
			"stardust":
				p += Vector2(v.x + w * 30.0, v.y) * delta
				_rot[i] += _spin[i] * 0.3 * delta
		if kind == "embers" or kind == "stardust":
			_life[i] -= delta
			if _life[i] <= 0.0:
				_spawn(i, false)
				if kind == "stardust":
					_p[i] = Vector2(_rng.randf_range(area.position.x, area.end.x), _rng.randf_range(area.position.y, area.end.y))
				continue
		if p.y > bottom:
			p.y -= h
			p.x = _rng.randf_range(area.position.x - 40.0, area.end.x + 40.0)
		elif p.y < top:
			p.y += h
			p.x = _rng.randf_range(area.position.x - 40.0, area.end.x + 40.0)
		var margin := 260.0 if kind == "fog" else 50.0
		if p.x < area.position.x - margin:
			p.x += area.size.x + margin * 2.0
		elif p.x > area.end.x + margin:
			p.x -= area.size.x + margin * 2.0
		_p[i] = p


func _draw() -> void:
	var tex := U.atlas()
	if tex == null or kind == "" or _alpha <= 0.0:
		return
	var a := _alpha
	match kind:
		"rain":
			var ang := atan2(1.0, wind * 0.28 * 1.0)
			var spd := 1.0 + 0.6 * speed01
			for i in _n:
				var c := _col[i]
				c.a *= a
				var ln := lerpf(16.0, 34.0, _z[i]) * spd
				U.spr_xf(self, tex, B.STREAK, _p[i], ang, ln, _sz[i] * 2.4, c)
		"snow":
			for i in _n:
				var c := _col[i]
				c.a *= a
				if _sz[i] > 4.8:
					U.spr_xf(self, tex, B.SNOWFLAKE, _p[i], _rot[i] * 0.4, _sz[i] * 1.3, _sz[i] * 1.3, c)
				else:
					U.spr(self, tex, B.DISC, _p[i], _sz[i], c)
		"leaves":
			for i in _n:
				var c := _col[i]
				c.a *= a
				var flip := 0.3 + 0.7 * absf(sin(_t * 2.0 + _ph[i]))
				U.spr_xf(self, tex, B.LEAF, _p[i], _rot[i], _sz[i], _sz[i] * flip, c)
		"bubbles":
			for i in _n:
				var c := _col[i]
				c.a *= a
				U.spr(self, tex, B.BUBBLE, _p[i], _sz[i], c)
		"fog":
			for i in _n:
				var c := _col[i]
				c.a *= a
				var br := 1.0 + 0.06 * sin(_t * 0.4 + _ph[i])
				U.spr_xf(self, tex, B.SMOKE, _p[i], _ph[i], _sz[i] * 1.5 * br, _sz[i] * 0.75 * br, c)
		"stardust":
			for i in _n:
				var k := 1.0 - _life[i] / _max[i]
				var tw := sin(k * PI)
				var c := _col[i]
				c.a = tw * lerpf(0.5, 0.95, _z[i]) * a
				U.spr_xf(self, tex, B.SPARKLE, _p[i], _rot[i], _sz[i] * (0.5 + 0.5 * tw), _sz[i] * (0.5 + 0.5 * tw), c)


func _draw_glow() -> void:
	var tex := U.atlas()
	if tex == null or kind == "" or _alpha <= 0.0:
		return
	var a := _alpha
	var halos := Tuning.quality > 0
	match kind:
		"embers":
			for i in _n:
				var k := clampf(_life[i] / _max[i], 0.0, 1.0)
				var fl := 0.65 + 0.35 * sin(_t * 13.0 + _ph[i] * 7.0)
				var c := _col[i]
				var r := _sz[i] * (0.4 + 0.6 * k)
				var al := smoothstep(0.0, 0.25, k) * fl * a
				if halos:
					U.spr(_glow, tex, B.GLOW, _p[i], r * 6.0, Color(c, 0.4 * al))
				var v := Vector2(_v[i].x + wind * 60.0, _v[i].y)
				U.spr_xf(_glow, tex, B.STREAK, _p[i] - v.normalized() * r * 1.5, v.angle(), r * 2.4, maxf(r * 1.1, 1.5), Color(c, 0.7 * al))
				U.spr(_glow, tex, B.DISC, _p[i], r * 0.6, Color(1.0, 0.92, 0.7, al))
		"fireflies":
			for i in _n:
				var f := pow(0.5 + 0.5 * sin(_t * (1.4 + _z[i]) + _ph[i] * 4.0), 2.0)
				var c := _col[i]
				if halos:
					U.spr(_glow, tex, B.GLOW, _p[i], _sz[i] * 7.0, Color(c, 0.5 * f * a))
				U.spr(_glow, tex, B.DISC, _p[i], _sz[i] * 0.5, Color(c.lightened(0.4), (0.45 + 0.55 * f) * a))
		"stardust":
			if halos:
				for i in _n:
					var k := 1.0 - _life[i] / _max[i]
					var tw := sin(k * PI)
					U.spr(_glow, tex, B.GLOW, _p[i], _sz[i] * 2.6, Color(_col[i], 0.4 * tw * a))
		"snow":
			if halos:
				for i in _n:
					if _z[i] > 0.75:
						U.spr(_glow, tex, B.GLOW, _p[i], _sz[i] * 3.0, Color(0.85, 0.95, 1.0, 0.14 * a))
