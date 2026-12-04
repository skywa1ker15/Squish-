class_name FxLayer
extends Node2D
## Pooled particle / ring / splat / floating-text effects drawn in screen space.
## Particles live in a fixed ring buffer (MAX_PARTICLES); when full the oldest slot is recycled.
## Normal-blend shapes are drawn by this node, soft glows by an additive child node.

const U := preload("res://scripts/fx/fx_util.gd")

const MAX_PARTICLES := 350
const MAX_RINGS := 28
const MAX_SPLATS := 22
const MAX_TEXTS := 18

enum { K_CIRCLE, K_STAR, K_GOO, K_SPARK, K_HEART, K_CONFETTI, K_BUBBLE, K_SQUARE, K_SPARKLE }
const KIND_IDS := {
	"circle": K_CIRCLE, "star": K_STAR, "goo": K_GOO, "spark": K_SPARK, "heart": K_HEART,
	"confetti": K_CONFETTI, "bubble": K_BUBBLE, "square": K_SQUARE, "sparkle": K_SPARKLE,
}
# flags
const F_GLOW := 1          ## soft additive halo
const F_POP := 2           ## scale in quickly (pop) instead of starting full size
const F_SWAY := 4          ## sideways sine sway (hearts, bubbles)
const F_POP_END := 8       ## spawn a tiny ring when it dies (bubbles)
const F_TWINKLE := 16      ## flickering alpha

const FESTIVE := [Color("ff6fa8"), Color("ffd23f"), Color("3fd8b4"), Color("5ab8ff"), Color("a27bff"), Color("ff8a65")]
const GOLD := Color("ffd23f")
const GOLD_LIGHT := Color("fff1a8")

## Screen bounds used to keep floating text readable.
var bounds := Rect2(0, 0, 720, 1280)

var _pos := PackedVector2Array()
var _vel := PackedVector2Array()
var _life := PackedFloat32Array()
var _max := PackedFloat32Array()
var _size := PackedFloat32Array()
var _rot := PackedFloat32Array()
var _spin := PackedFloat32Array()
var _grav := PackedFloat32Array()
var _drag := PackedFloat32Array()
var _seed := PackedFloat32Array()
var _col := PackedColorArray()
var _kind := PackedInt32Array()
var _flags := PackedInt32Array()
var _head := 0
var _alive := 0

var _rings: Array = []      # {p, c, r0, r1, w, life, max, delay}
var _splats: Array = []     # {p, n, c, life, max, delay, blobs: PackedVector3Array}
var _texts: Array = []      # {p, text, c, size, life, max, w}
var _pending: Array = []    # [time_left, Callable]

var _rng := RandomNumberGenerator.new()
var _glow: Node2D
var _t := 0.0


func _init() -> void:
	_rng.randomize()
	_pos.resize(MAX_PARTICLES)
	_vel.resize(MAX_PARTICLES)
	_life.resize(MAX_PARTICLES)
	_max.resize(MAX_PARTICLES)
	_size.resize(MAX_PARTICLES)
	_rot.resize(MAX_PARTICLES)
	_spin.resize(MAX_PARTICLES)
	_grav.resize(MAX_PARTICLES)
	_drag.resize(MAX_PARTICLES)
	_seed.resize(MAX_PARTICLES)
	_col.resize(MAX_PARTICLES)
	_kind.resize(MAX_PARTICLES)
	_flags.resize(MAX_PARTICLES)
	_life.fill(0.0)
	_glow = Node2D.new()
	_glow.name = "Glow"
	_glow.material = U.add_material()
	_glow.draw.connect(_draw_glow)
	add_child(_glow)


func _ready() -> void:
	if get_parent() is CanvasItem and not (get_parent() is Control):
		bounds = get_viewport().get_visible_rect()


# =============================================================================================== public API

func burst(pos: Vector2, color: Color, count: int = 12, speed: float = 260.0, size: float = 8.0, kind: String = "circle", gravity: float = 0.0, life: float = 0.6) -> void:
	var k: int = KIND_IDS.get(kind, K_CIRCLE)
	var flags := 0
	if k == K_SPARK or k == K_STAR or k == K_SPARKLE:
		flags |= F_GLOW
	if k == K_BUBBLE:
		flags |= F_SWAY | F_POP_END
	if k == K_HEART:
		flags |= F_SWAY | F_POP
	for i in count:
		var a := _rng.randf() * TAU
		var v := Vector2(cos(a), sin(a)) * speed * _rng.randf_range(0.45, 1.0)
		var c := color
		if k == K_CONFETTI:
			c = FESTIVE[_rng.randi_range(0, FESTIVE.size() - 1)] if _rng.randf() < 0.6 else color
		_emit(pos, v, k, c, size * _rng.randf_range(0.7, 1.2), life * _rng.randf_range(0.75, 1.15), gravity, 1.6, flags)


func ring(pos: Vector2, color: Color, radius: float = 80.0, width: float = 6.0, life: float = 0.4) -> void:
	_add_ring(pos, color, radius * 0.25, radius, width, life, 0.0)


## Goo splat (impacts, hits). normal = surface normal pointing away from the surface.
func splash(pos: Vector2, normal: Vector2, color: Color, amount: float = 1.0) -> void:
	var n := normal.normalized() if normal.length_squared() > 0.0001 else Vector2.UP
	var amt := clampf(amount, 0.2, 3.0)
	var drops := int(round(6.0 + 8.0 * amt))
	for i in drops:
		var a := n.angle() + _rng.randf_range(-1.15, 1.15)
		var sp := _rng.randf_range(160.0, 420.0) * (0.75 + 0.25 * amt)
		var c := color.lightened(_rng.randf_range(-0.08, 0.2))
		_emit(pos + n * 4.0, Vector2(cos(a), sin(a)) * sp, K_GOO, c, _rng.randf_range(4.5, 9.0) * (0.8 + 0.25 * amt), _rng.randf_range(0.45, 0.75), 980.0, 1.2, 0)
	_add_splat(pos + n * 2.0, n, color, 0.7 + 0.35 * amt, 0.0)
	# tiny sheen droplets
	for i in int(3 + 2 * amt):
		var a2 := n.angle() + _rng.randf_range(-0.7, 0.7)
		_emit(pos, Vector2(cos(a2), sin(a2)) * _rng.randf_range(250.0, 520.0), K_CIRCLE, color.lightened(0.45), _rng.randf_range(2.0, 3.5), 0.4, 900.0, 1.0, 0)


func float_text(pos: Vector2, text: String, color: Color = Color.WHITE, size: int = 40, life: float = 0.9) -> void:
	if _texts.size() >= MAX_TEXTS:
		_texts.pop_front()
	var f := UiKit.font(700)
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var p := pos
	if bounds.size.x > w + 24.0:
		p.x = clampf(p.x, bounds.position.x + w * 0.5 + 12.0, bounds.end.x - w * 0.5 - 12.0)
	_texts.append({"p": p, "text": text, "c": color, "size": size, "life": life, "max": life, "w": w,
		"o": color.darkened(0.65).lerp(Color("3a1030"), 0.4) if color.get_luminance() > 0.35 else Color(1, 1, 1, 0.92)})


## Collection effect by cosmetic id (pop, confetti, stars, bubbles, hearts, fireworks).
func collect_effect(effect_id: String, pos: Vector2, color: Color, rare: bool = false) -> void:
	var c := GOLD if rare else color
	var m := 1.6 if rare else 1.0
	match effect_id:
		"confetti":
			_fx_confetti(pos, c, m)
		"stars":
			_fx_stars(pos, c, m)
		"bubbles":
			_fx_bubbles(pos, c, m)
		"hearts":
			_fx_hearts(pos, c, m)
		"fireworks":
			_fx_fireworks(pos, c, m, rare)
		_:
			_fx_pop(pos, c, m)
	if rare:
		# golden flourish shared by every effect
		_add_ring(pos, GOLD_LIGHT, 20.0, 120.0, 8.0, 0.5, 0.0)
		_add_ring(pos, GOLD, 10.0, 80.0, 5.0, 0.45, 0.08)
		for i in 8:
			var a := TAU * float(i) / 8.0 + _rng.randf() * 0.3
			_emit(pos, Vector2(cos(a), sin(a)) * _rng.randf_range(160.0, 280.0), K_SPARKLE, GOLD_LIGHT, _rng.randf_range(9.0, 14.0), _rng.randf_range(0.5, 0.75), 0.0, 2.6, F_GLOW | F_TWINKLE)
		_emit(pos, Vector2.ZERO, K_CIRCLE, Color(1, 1, 0.85, 0.85), 34.0, 0.16, 0.0, 0.0, F_GLOW)


## Big combo / milestone celebration (level 1..4 escalates).
func celebrate(pos: Vector2, level: int = 1) -> void:
	var lvl := clampi(level, 1, 4)
	_add_ring(pos, GOLD_LIGHT, 30.0, 150.0 + 40.0 * lvl, 10.0, 0.55, 0.0)
	_add_ring(pos, Color("ff6fa8"), 20.0, 110.0 + 30.0 * lvl, 7.0, 0.5, 0.08)
	var stars := 10 + 5 * lvl
	for i in stars:
		var a := TAU * float(i) / float(stars) + _rng.randf() * 0.2
		var col: Color = FESTIVE[i % FESTIVE.size()]
		_emit(pos, Vector2(cos(a), sin(a)) * _rng.randf_range(260.0, 420.0 + 60.0 * lvl), K_STAR, col, _rng.randf_range(10.0, 15.0), _rng.randf_range(0.7, 1.0), 380.0, 1.8, F_GLOW)
	for i in 6 + 2 * lvl:
		var a2 := _rng.randf() * TAU
		_emit(pos, Vector2(cos(a2), sin(a2)) * _rng.randf_range(80.0, 220.0), K_SPARKLE, Color.WHITE, _rng.randf_range(8.0, 14.0), _rng.randf_range(0.5, 0.8), 0.0, 2.0, F_GLOW | F_TWINKLE)
	_emit(pos, Vector2.ZERO, K_CIRCLE, Color(1, 1, 0.9, 0.7), 50.0 + 10.0 * lvl, 0.2, 0.0, 0.0, F_GLOW)
	if lvl >= 2:
		_confetti_cone(pos, 26 + 8 * lvl, 560.0, -PI * 0.5, 1.25)
		_add_ring(pos, Color("3fd8b4"), 40.0, 200.0 + 30.0 * lvl, 6.0, 0.6, 0.16)
	if lvl >= 3:
		var w := bounds.size.x
		for j in 3:
			var off := Vector2((float(j) - 1.0) * w * 0.3, -120.0 - 60.0 * float(j % 2))
			_queue(0.12 + 0.16 * float(j), _firework_burst.bind(pos + off, FESTIVE[(j * 2 + 1) % FESTIVE.size()], 1.0 + 0.2 * float(lvl - 3)))
	if lvl >= 4:
		# confetti rain over the whole width + golden shockwave
		_queue(0.05, _confetti_rain.bind(46))
		_add_ring(pos, GOLD, 60.0, 340.0, 12.0, 0.75, 0.1)
		_queue(0.55, _firework_burst.bind(pos + Vector2(0, -60), GOLD, 1.4))


func death_explosion(pos: Vector2, color: Color, color2: Color) -> void:
	_emit(pos, Vector2.ZERO, K_CIRCLE, Color(1, 1, 1, 0.9), 90.0, 0.22, 0.0, 0.0, F_GLOW)
	_add_ring(pos, Color.WHITE, 30.0, 240.0, 12.0, 0.5, 0.0)
	_add_ring(pos, color.lightened(0.3), 20.0, 190.0, 10.0, 0.55, 0.07)
	_add_ring(pos, color2.lightened(0.2), 10.0, 140.0, 8.0, 0.6, 0.15)
	for i in 40:
		var a := _rng.randf() * TAU
		var c := color if i % 3 != 0 else color2
		c = c.lightened(_rng.randf_range(-0.1, 0.2))
		_emit(pos, Vector2(cos(a), sin(a)) * _rng.randf_range(260.0, 900.0), K_GOO, c, _rng.randf_range(6.0, 15.0), _rng.randf_range(0.7, 1.2), 1100.0, 1.0, 0)
	for i in 14:
		var a2 := _rng.randf() * TAU
		_emit(pos, Vector2(cos(a2), sin(a2)) * _rng.randf_range(400.0, 800.0), K_SPARK, Color(1, 1, 1), _rng.randf_range(5.0, 8.0), _rng.randf_range(0.35, 0.55), 300.0, 2.5, F_GLOW)
	for i in 8:
		var a3 := TAU * float(i) / 8.0 + _rng.randf_range(-0.3, 0.3)
		var d := _rng.randf_range(70.0, 170.0)
		var sp := pos + Vector2(cos(a3), sin(a3)) * d
		_add_splat(sp, Vector2(cos(a3), sin(a3)), color if i % 2 == 0 else color2, _rng.randf_range(0.8, 1.5), 0.05 + d / 1400.0)


func clear() -> void:
	_life.fill(0.0)
	_alive = 0
	_rings.clear()
	_splats.clear()
	_texts.clear()
	_pending.clear()
	queue_redraw()
	_glow.queue_redraw()


## Number of live particles (<= MAX_PARTICLES).
func particle_count() -> int:
	return _alive


func is_idle() -> bool:
	return _alive == 0 and _rings.is_empty() and _splats.is_empty() and _texts.is_empty() and _pending.is_empty()


# =============================================================================================== effects

func _fx_pop(pos: Vector2, c: Color, m: float) -> void:
	_add_ring(pos, c.lightened(0.35), 12.0, 62.0 * m, 7.0, 0.32, 0.0)
	var n := int(10 * m)
	for i in n:
		var a := TAU * float(i) / float(n) + _rng.randf_range(-0.2, 0.2)
		_emit(pos, Vector2(cos(a), sin(a)) * _rng.randf_range(260.0, 420.0) * m, K_CIRCLE, c.lightened(_rng.randf_range(0.0, 0.3)), _rng.randf_range(6.0, 10.0) * sqrt(m), _rng.randf_range(0.4, 0.58), 260.0, 4.5, F_POP)
	for i in 4:
		var a2 := _rng.randf() * TAU
		_emit(pos, Vector2(cos(a2), sin(a2)) * _rng.randf_range(80.0, 160.0), K_SPARKLE, Color.WHITE, _rng.randf_range(7.0, 10.0), 0.4, 0.0, 3.0, F_GLOW)


func _fx_confetti(pos: Vector2, c: Color, m: float) -> void:
	_confetti_cone(pos, int(16 * m), 420.0 * sqrt(m), -PI * 0.5, 1.1, c)
	_add_ring(pos, c.lightened(0.4), 10.0, 46.0 * m, 5.0, 0.28, 0.0)


func _fx_stars(pos: Vector2, c: Color, m: float) -> void:
	var n := int(7 * m)
	for i in n:
		var a := TAU * float(i) / float(n) + _rng.randf_range(-0.25, 0.25)
		var col := c.lightened(0.15) if i % 2 == 0 else Color("fff3a0")
		_emit(pos, Vector2(cos(a), sin(a)) * _rng.randf_range(170.0, 290.0) * m, K_STAR, col, _rng.randf_range(10.0, 14.0) * sqrt(m), _rng.randf_range(0.5, 0.7), 200.0, 2.6, F_GLOW | F_POP)
	_add_ring(pos, Color("fff3a0"), 10.0, 54.0 * m, 5.0, 0.3, 0.0)


func _fx_bubbles(pos: Vector2, c: Color, m: float) -> void:
	var n := int(8 * m)
	for i in n:
		var v := Vector2(_rng.randf_range(-220.0, 220.0), _rng.randf_range(-320.0, -90.0)) * m
		_emit(pos + Vector2(_rng.randf_range(-12, 12), _rng.randf_range(-8, 8)), v, K_BUBBLE, c.lightened(0.35), _rng.randf_range(8.0, 16.0) * sqrt(m), _rng.randf_range(0.6, 0.95), -90.0, 2.8, F_SWAY | F_POP_END | F_POP)
	_add_ring(pos, c.lightened(0.5), 10.0, 52.0 * m, 4.0, 0.3, 0.0)


func _fx_hearts(pos: Vector2, c: Color, m: float) -> void:
	var n := int(6 * m)
	var pinks := [Color("ff4f86"), Color("ff7aa8"), Color("ff9ec7"), c]
	for i in n:
		var a := -PI * 0.5 + _rng.randf_range(-1.1, 1.1)
		_emit(pos, Vector2(cos(a), sin(a)) * _rng.randf_range(120.0, 240.0) * m, K_HEART, pinks[i % pinks.size()], _rng.randf_range(11.0, 16.0) * sqrt(m), _rng.randf_range(0.7, 0.95), -60.0, 2.4, F_SWAY | F_POP | F_GLOW)
	_add_ring(pos, Color("ff7aa8"), 10.0, 56.0 * m, 6.0, 0.32, 0.0)


func _fx_fireworks(pos: Vector2, c: Color, m: float, rare: bool) -> void:
	_firework_burst(pos, c, m)
	if rare:
		for j in 3:
			var a := TAU * float(j) / 3.0 + _rng.randf() * 0.5
			_queue(0.18 + 0.1 * float(j), _crackle.bind(pos + Vector2(cos(a), sin(a)) * 70.0, FESTIVE[(j * 2) % FESTIVE.size()]))


func _firework_burst(pos: Vector2, c: Color, m: float) -> void:
	var n := int(18 * m)
	for i in n:
		var a := TAU * float(i) / float(n) + _rng.randf_range(-0.08, 0.08)
		var col := c if i % 3 != 0 else c.lightened(0.55)
		_emit(pos, Vector2(cos(a), sin(a)) * _rng.randf_range(300.0, 400.0) * sqrt(m), K_SPARK, col, _rng.randf_range(4.0, 6.0) * sqrt(m), _rng.randf_range(0.55, 0.75), 260.0, 2.2, F_GLOW)
	_emit(pos, Vector2.ZERO, K_CIRCLE, Color(c.lightened(0.6), 0.8), 26.0 * m, 0.14, 0.0, 0.0, F_GLOW)
	_add_ring(pos, c.lightened(0.4), 8.0, 70.0 * m, 4.0, 0.3, 0.0)


func _crackle(pos: Vector2, c: Color) -> void:
	for i in 8:
		var a := _rng.randf() * TAU
		_emit(pos, Vector2(cos(a), sin(a)) * _rng.randf_range(90.0, 170.0), K_SPARKLE, c.lightened(0.4), _rng.randf_range(6.0, 9.0), _rng.randf_range(0.3, 0.45), 120.0, 2.0, F_GLOW | F_TWINKLE)


func _confetti_cone(pos: Vector2, n: int, speed: float, dir: float, spread: float, tint: Color = Color(0, 0, 0, 0)) -> void:
	for i in n:
		var a := dir + _rng.randf_range(-spread, spread)
		var c: Color = FESTIVE[_rng.randi_range(0, FESTIVE.size() - 1)]
		if tint.a > 0.0 and i % 3 == 0:
			c = tint
		_emit(pos, Vector2(cos(a), sin(a)) * speed * _rng.randf_range(0.45, 1.0), K_CONFETTI, c, _rng.randf_range(9.0, 13.0), _rng.randf_range(0.9, 1.4), 900.0, 2.6, 0)


func _confetti_rain(n: int) -> void:
	for i in n:
		var p := Vector2(_rng.randf_range(bounds.position.x, bounds.end.x), bounds.position.y - _rng.randf_range(0.0, 140.0))
		var c: Color = FESTIVE[_rng.randi_range(0, FESTIVE.size() - 1)]
		_emit(p, Vector2(_rng.randf_range(-60, 60), _rng.randf_range(160, 380)), K_CONFETTI, c, _rng.randf_range(8.0, 12.0), _rng.randf_range(1.8, 2.6), 260.0, 0.6, 0)


# =============================================================================================== pools

func _emit(p: Vector2, v: Vector2, kind: int, c: Color, size: float, life: float, grav: float, drag: float, flags: int) -> void:
	var i := _head
	_head = (_head + 1) % MAX_PARTICLES
	if _life[i] <= 0.0:
		_alive += 1
	_pos[i] = p
	_vel[i] = v
	_kind[i] = kind
	_col[i] = c
	_size[i] = size
	_life[i] = life
	_max[i] = life
	_grav[i] = grav
	_drag[i] = drag
	_flags[i] = flags
	_rot[i] = _rng.randf() * TAU
	_spin[i] = _rng.randf_range(-7.0, 7.0) if kind == K_CONFETTI or kind == K_SQUARE else _rng.randf_range(-3.0, 3.0)
	_seed[i] = _rng.randf() * TAU


func _add_ring(p: Vector2, c: Color, r0: float, r1: float, w: float, life: float, delay: float) -> void:
	if _rings.size() >= MAX_RINGS:
		_rings.pop_front()
	_rings.append({"p": p, "c": c, "r0": r0, "r1": r1, "w": w, "life": life, "max": life, "delay": delay})


func _add_splat(p: Vector2, n: Vector2, c: Color, scale: float, delay: float) -> void:
	if _splats.size() >= MAX_SPLATS:
		_splats.pop_front()
	var tan := Vector2(-n.y, n.x)
	var blobs := PackedVector3Array()
	var base := 15.0 * scale
	blobs.append(Vector3(0, 0, base))
	var k := 5 + _rng.randi_range(0, 3)
	for i in k:
		var along := _rng.randf_range(-2.2, 2.2) * base
		var off := tan * along + n * _rng.randf_range(-0.3, 0.6) * base
		var r := base * _rng.randf_range(0.28, 0.6) * (1.0 - absf(along) / (base * 3.2))
		blobs.append(Vector3(off.x, off.y, maxf(r, 2.5)))
	# flung droplets
	for i in 3:
		var off2 := (n * _rng.randf_range(1.2, 2.2) + tan * _rng.randf_range(-1.6, 1.6)) * base
		blobs.append(Vector3(off2.x, off2.y, base * _rng.randf_range(0.14, 0.24)))
	_splats.append({"p": p, "n": n, "c": c, "life": 0.75, "max": 0.75, "delay": delay, "blobs": blobs})


func _queue(t: float, cb: Callable) -> void:
	if _pending.size() < 24:
		_pending.append([t, cb])


# =============================================================================================== update

func _process(frame_delta: float) -> void:
	# clamp so a hitch (shader compile, GC) never skips whole effects
	var delta := minf(frame_delta, 0.05)
	_t += delta
	# delayed events
	if not _pending.is_empty():
		var i := _pending.size() - 1
		while i >= 0:
			var e: Array = _pending[i]
			e[0] = float(e[0]) - delta
			if float(e[0]) <= 0.0:
				_pending.remove_at(i)
				(e[1] as Callable).call()
			i -= 1
	if _alive > 0:
		var alive := 0
		for i in MAX_PARTICLES:
			var l := _life[i]
			if l <= 0.0:
				continue
			l -= delta
			if l <= 0.0:
				_life[i] = 0.0
				if _flags[i] & F_POP_END:
					_add_ring(_pos[i], Color(_col[i], 0.8), _size[i] * 0.6, _size[i] * 1.8, 2.0, 0.18, 0.0)
				continue
			_life[i] = l
			alive += 1
			var v := _vel[i]
			v.y += _grav[i] * delta
			v *= maxf(0.0, 1.0 - _drag[i] * delta)
			var p := _pos[i] + v * delta
			if _flags[i] & F_SWAY:
				p.x += sin(_t * 6.0 + _seed[i]) * 40.0 * delta
			_pos[i] = p
			_vel[i] = v
			_rot[i] += _spin[i] * delta
		_alive = alive
	var j := _rings.size() - 1
	while j >= 0:
		var r: Dictionary = _rings[j]
		if r.delay > 0.0:
			r.delay -= delta
		else:
			r.life -= delta
			if r.life <= 0.0:
				_rings.remove_at(j)
		j -= 1
	j = _splats.size() - 1
	while j >= 0:
		var s: Dictionary = _splats[j]
		if s.delay > 0.0:
			s.delay -= delta
		else:
			s.life -= delta
			s.p += s.n * 6.0 * delta + Vector2(0, 18.0) * delta
			if s.life <= 0.0:
				_splats.remove_at(j)
		j -= 1
	j = _texts.size() - 1
	while j >= 0:
		var tx: Dictionary = _texts[j]
		tx.life -= delta
		var k: float = 1.0 - tx.life / tx.max
		tx.p.y -= (110.0 * (1.0 - k) + 15.0) * delta
		if tx.life <= 0.0:
			_texts.remove_at(j)
		j -= 1
	queue_redraw()
	_glow.queue_redraw()


# =============================================================================================== draw

func _scale_of(i: int) -> float:
	var k := 1.0 - _life[i] / _max[i]
	var s := 1.0 - smoothstep(0.55, 1.0, k)
	if _flags[i] & F_POP:
		var g := clampf(k / 0.14, 0.0, 1.0)
		s *= 0.3 + 0.7 * g + 0.2 * sin(g * PI)
	return maxf(s, 0.0)


func _alpha_of(i: int) -> float:
	var k := 1.0 - _life[i] / _max[i]
	var a := 1.0 - smoothstep(0.6, 1.0, k)
	if _flags[i] & F_TWINKLE:
		a *= 0.55 + 0.45 * sin(_t * 30.0 + _seed[i] * 5.0)
	return a


func _draw() -> void:
	# splats under particles
	for s in _splats:
		if s.delay > 0.0:
			continue
		var k: float = 1.0 - s.life / s.max
		var grow := minf(k / 0.12, 1.0)
		var sc := (0.4 + 0.6 * grow) * (1.0 + 0.12 * sin(minf(k / 0.25, 1.0) * PI)) * (1.0 - 0.35 * smoothstep(0.5, 1.0, k))
		var a := 1.0 - smoothstep(0.55, 1.0, k)
		var c: Color = s.c
		var shade := Color(c.darkened(0.22), a * 0.9)
		var body := Color(c, a * 0.95)
		var blobs: PackedVector3Array = s.blobs
		for b in blobs:
			draw_circle(s.p + Vector2(b.x, b.y) * sc + Vector2(0, 2.0), b.z * sc, shade)
		for b in blobs:
			draw_circle(s.p + Vector2(b.x, b.y) * sc, b.z * sc * 0.92, body)
		var b0 := blobs[0]
		draw_circle(s.p + Vector2(-0.3, -0.35) * b0.z * sc, b0.z * sc * 0.28, Color(1, 1, 1, a * 0.55))
	if _alive > 0:
		for i in MAX_PARTICLES:
			if _life[i] <= 0.0:
				continue
			var sc := _scale_of(i)
			if sc <= 0.01:
				continue
			var a := _alpha_of(i)
			var c := _col[i]
			c.a *= a
			var r := _size[i] * sc
			var p := _pos[i]
			match _kind[i]:
				K_CIRCLE:
					draw_circle(p, r, c)
					if r > 4.5:
						draw_circle(p + Vector2(-0.32, -0.32) * r, r * 0.32, Color(1, 1, 1, c.a * 0.5))
				K_GOO:
					var v := _vel[i]
					var sp := v.length()
					var st := 1.0 + clampf(sp / 700.0, 0.0, 1.1)
					draw_set_transform(p, v.angle(), Vector2(st, 1.0 / sqrt(st)))
					draw_circle(Vector2.ZERO, r, c)
					draw_circle(Vector2(r * 0.2, -r * 0.35), r * 0.3, Color(1, 1, 1, c.a * 0.5))
					draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
				K_SPARK:
					var tail := _vel[i] * 0.045
					draw_line(p - tail, p, c, maxf(r * 0.45, 1.0), true)
					draw_circle(p, maxf(r * 0.3, 1.0), Color(1, 1, 1, c.a))
				K_STAR:
					draw_set_transform(p, _rot[i], Vector2(r, r))
					draw_colored_polygon(U.star(), c)
					draw_polyline(U.closed("star", U.star()), c.darkened(0.25), 1.6 / maxf(r, 1.0), true)
					draw_set_transform(p + Vector2(-0.08, -0.12) * r, _rot[i], Vector2(r * 0.45, r * 0.45))
					draw_colored_polygon(U.star(), Color(1, 1, 1, c.a * 0.55))
					draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
				K_HEART:
					draw_set_transform(p, sin(_t * 4.0 + _seed[i]) * 0.25, Vector2(r, r))
					draw_colored_polygon(U.heart(), c)
					draw_polyline(U.closed("heart", U.heart()), c.darkened(0.3), 1.6 / maxf(r, 1.0), true)
					draw_circle(Vector2(-0.42, -0.38), 0.2, Color(1, 1, 1, c.a * 0.65))
					draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
				K_CONFETTI:
					var flip := cos(_t * 9.0 + _seed[i] * 3.0)
					draw_set_transform(p, _rot[i], Vector2(r * 0.55, r * 0.32 * maxf(absf(flip), 0.12)))
					draw_colored_polygon(U.square(), c if flip > 0.0 else c.darkened(0.25))
					draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
				K_BUBBLE:
					draw_circle(p, r, Color(c, c.a * 0.14))
					draw_arc(p, r, 0.0, TAU, 20, Color(c.lightened(0.2), c.a * 0.9), maxf(r * 0.14, 1.5), true)
					draw_arc(p, r * 0.7, PI * 1.1, PI * 1.45, 6, Color(1, 1, 1, c.a * 0.9), maxf(r * 0.16, 1.2), true)
				K_SQUARE:
					draw_set_transform(p, _rot[i], Vector2(r, r))
					draw_colored_polygon(U.square(), c)
					draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
				K_SPARKLE:
					draw_set_transform(p, _rot[i] * 0.3, Vector2(r, r))
					draw_colored_polygon(U.sparkle(), c)
					draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# rings
	for rg in _rings:
		if rg.delay > 0.0:
			continue
		var k: float = 1.0 - rg.life / rg.max
		var e := 1.0 - pow(1.0 - k, 3.0)
		var rad: float = lerpf(rg.r0, rg.r1, e)
		var w: float = maxf(rg.w * (1.0 - k * 0.85), 1.0)
		var c: Color = rg.c
		c.a *= pow(1.0 - k, 1.3)
		draw_arc(rg.p, rad, 0.0, TAU, 48, c, w, true)
	# floating text on top
	if not _texts.is_empty():
		var f := UiKit.font(700)
		for tx in _texts:
			var k: float = 1.0 - tx.life / tx.max
			var g := clampf(k / 0.18, 0.0, 1.0)
			var sc := 0.4 + 0.6 * g + 0.22 * sin(g * PI)
			var a := 1.0 - smoothstep(0.65, 1.0, k)
			var fs: int = tx.size
			var w: float = tx.w
			draw_set_transform(tx.p, 0.0, Vector2(sc, sc))
			var o := Vector2(-w * 0.5, fs * 0.35)
			var oc: Color = tx.o
			var outline := maxi(4, fs / 6)
			draw_string_outline(f, o + Vector2(0, fs * 0.08), tx.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, outline + 2, Color(0, 0, 0, 0.22 * a))
			draw_string_outline(f, o, tx.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, outline, Color(oc, oc.a * a))
			draw_string(f, o, tx.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(tx.c, (tx.c as Color).a * a))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_glow() -> void:
	var tex := U.glow_tex()
	if _alive > 0:
		for i in MAX_PARTICLES:
			if _life[i] <= 0.0 or not (_flags[i] & F_GLOW):
				continue
			var sc := _scale_of(i)
			var a := _alpha_of(i)
			var r := _size[i] * maxf(sc, 0.3) * (2.6 if _kind[i] != K_CIRCLE else 1.6)
			var c := _col[i]
			_glow.draw_texture_rect(tex, Rect2(_pos[i].x - r, _pos[i].y - r, r * 2.0, r * 2.0), false, Color(c, c.a * a * 0.55))
	for rg in _rings:
		if rg.delay > 0.0:
			continue
		var k: float = 1.0 - rg.life / rg.max
		var e := 1.0 - pow(1.0 - k, 3.0)
		var rad: float = lerpf(rg.r0, rg.r1, e)
		var c: Color = rg.c
		_glow.draw_arc(rg.p, rad, 0.0, TAU, 40, Color(c, c.a * 0.22 * (1.0 - k)), rg.w * 3.0, true)
