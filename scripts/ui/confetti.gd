extends Control
## Lightweight confetti / sparkle burst drawn with _draw (pooled arrays, no nodes per particle).

const COLORS := [Color("ff6fa8"), Color("ffd23f"), Color("3fd8b4"), Color("5ab8ff"), Color("9b6bff"), Color("ff7a59"), Color("ffffff")]
const MAX := 220

var gravity := 1400.0
var free_when_done := false

var _p: Array[Vector2] = []
var _v: Array[Vector2] = []
var _rot: Array[float] = []
var _spin: Array[float] = []
var _life: Array[float] = []
var _col: Array[Color] = []
var _kind: Array[int] = []
var _sz: Array[float] = []
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rng.randomize()
	set_process(false)


func burst(at: Vector2, count: int = 60, power: float = 900.0, colors: Array = []) -> void:
	var pal: Array = colors if colors.size() > 0 else COLORS
	for i in count:
		if _p.size() >= MAX:
			break
		var a := _rng.randf_range(-PI, 0.0) if _rng.randf() < 0.85 else _rng.randf_range(0.0, PI)
		var sp := _rng.randf_range(0.35, 1.0) * power
		_p.append(at)
		_v.append(Vector2(cos(a), sin(a)) * sp)
		_rot.append(_rng.randf() * TAU)
		_spin.append(_rng.randf_range(-12.0, 12.0))
		_life.append(_rng.randf_range(1.1, 2.0))
		_col.append(pal[_rng.randi() % pal.size()])
		_kind.append(_rng.randi() % 3)
		_sz.append(_rng.randf_range(9.0, 17.0))
	set_process(true)


func _process(delta: float) -> void:
	var i := _p.size() - 1
	while i >= 0:
		_life[i] -= delta
		if _life[i] <= 0.0:
			_p.remove_at(i); _v.remove_at(i); _rot.remove_at(i); _spin.remove_at(i)
			_life.remove_at(i); _col.remove_at(i); _kind.remove_at(i); _sz.remove_at(i)
		else:
			_v[i] = _v[i] * (1.0 - 1.8 * delta) + Vector2(sin(_rot[i]) * 60.0, gravity) * delta
			_p[i] += _v[i] * delta
			_rot[i] += _spin[i] * delta
		i -= 1
	queue_redraw()
	if _p.is_empty():
		set_process(false)
		if free_when_done:
			queue_free()


func _draw() -> void:
	for i in _p.size():
		var c: Color = _col[i]
		c.a = clampf(_life[i] * 2.0, 0.0, 1.0)
		var s: float = _sz[i]
		draw_set_transform(_p[i], _rot[i], Vector2(1.0, absf(cos(_rot[i] * 1.7)) * 0.8 + 0.2))
		match _kind[i]:
			0:
				draw_rect(Rect2(-s * 0.5, -s * 0.3, s, s * 0.6), c)
			1:
				draw_circle(Vector2.ZERO, s * 0.38, c)
			_:
				var pts := PackedVector2Array()
				for k in 10:
					var a := -PI * 0.5 + PI * k / 5.0
					var r := s * 0.6 if k % 2 == 0 else s * 0.26
					pts.append(Vector2(cos(a), sin(a)) * r)
				draw_colored_polygon(pts, c)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
