class_name FxLayer
extends Node2D
## Pooled particle / ring / splat / floating-text effects drawn in screen space.
## Particles live densely packed in fixed packed arrays (slots 0.._alive-1, swap-remove on death), so the
## update and both draw loops only touch LIVE particles (a fever aura with ~6 sparks costs ~6 iterations,
## not MAX_PARTICLES). When full, slots are recycled round-robin.
## Draw-call budget: every shape is a sprite from ONE baked atlas texture, so this node (normal blend:
## splats, particles, rings) is one batch, the additive "Glow" child is one batch and the "Text" child
## (font texture) is one more. Tuning.quality: 0 = ~40 % particles and no glow pass, 1 = ~70 %.

const U := preload("res://scripts/fx/fx_util.gd")
const B := preload("res://scripts/fx/atlas_baker.gd")

const MAX_PARTICLES := 350
const MAX_RINGS := 28
const MAX_SPLATS := 22
const MAX_TEXTS := 18
const MAX_AURAS := 3       ## fever_aura() slots (one per blob; the k-th call in a frame -> slot k)

enum { K_CIRCLE, K_STAR, K_GOO, K_SPARK, K_HEART, K_CONFETTI, K_BUBBLE, K_SQUARE, K_SPARKLE, K_STREAK, K_CHUNK }
const KIND_IDS := {
	"circle": K_CIRCLE, "star": K_STAR, "goo": K_GOO, "spark": K_SPARK, "heart": K_HEART,
	"confetti": K_CONFETTI, "bubble": K_BUBBLE, "square": K_SQUARE, "sparkle": K_SPARKLE,
	"streak": K_STREAK, "chunk": K_CHUNK,
}
# flags
const F_GLOW := 1          ## soft additive halo
const F_POP := 2           ## scale in quickly (pop) instead of starting full size
const F_SWAY := 4          ## sideways sine sway (hearts, bubbles)
const F_POP_END := 8       ## spawn a tiny ring when it dies (bubbles)
const F_TWINKLE := 16      ## flickering alpha
const F_KEEP := 32         ## never culled by the quality scaler (single key particles: flashes)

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
var _emit_ctr := 0

var _rings: Array = []      # {p, c, r0, r1, w, life, max, delay, rot, sq}
var _splats: Array = []     # {p, n, c, life, max, delay, blobs: PackedVector3Array}
var _texts: Array = []      # {p, text, c, size, life, max, w, o}
var _pending: Array = []    # [time_left, Callable]

# fever aura (fever_aura() is called every frame by the game, once per blob: only state is stored here)
var _aura_pos := PackedVector2Array()
var _aura_r := PackedFloat32Array()
var _aura_ttl := PackedFloat32Array()
var _aura_al := PackedFloat32Array()     # per-slot fade
var _aura_emit := PackedFloat32Array()
var _aura_calls := 0                     # fever_aura() calls since the last _process
var _aura_a := 0.0                       # max fade over all slots (0 = no aura drawn)
var _smash_heat := 0.0                   # recent smash() rate: rapid fever smashing gets lighter debris

var _rng := RandomNumberGenerator.new()
var _glow: Node2D
var _text: Node2D
var _t := 0.0
var _dirty := false


func _init() -> void:
	_rng.randomize()
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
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
	_aura_r.resize(MAX_AURAS)
	_aura_ttl.resize(MAX_AURAS)
	_aura_al.resize(MAX_AURAS)
	_aura_emit.resize(MAX_AURAS)
	_aura_ttl.fill(0.0)
	_aura_al.fill(0.0)
	_aura_emit.fill(0.0)
	_aura_pos.resize(MAX_AURAS)
	_glow = Node2D.new()
	_glow.name = "Glow"
	_glow.material = U.add_material()
	_glow.draw.connect(_draw_glow)
	add_child(_glow)
	_text = Node2D.new()
	_text.name = "Text"
	_text.draw.connect(_draw_text)
	add_child(_text)


func _ready() -> void:
	U.ensure_atlas(self)
	if get_parent() is CanvasItem and not (get_parent() is Control):
		bounds = get_viewport().get_visible_rect()


# =============================================================================================== public API

func burst(pos: Vector2, color: Color, count: int = 12, speed: float = 260.0, size: float = 8.0, kind: String = "circle", gravity: float = 0.0, life: float = 0.6) -> void:
	var k: int = KIND_IDS.get(kind, K_CIRCLE)
	var flags := 0
	if k == K_SPARK or k == K_STAR or k == K_SPARKLE or k == K_STREAK:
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
	_dirty = true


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
		_emit(pos, Vector2.ZERO, K_CIRCLE, Color(1, 1, 0.85, 0.85), 34.0, 0.16, 0.0, 0.0, F_GLOW | F_KEEP)


## Big combo / milestone celebration (level 1..4 escalates).
func celebrate(pos: Vector2, level: int = 1) -> void:
	var lvl := clampi(level, 1, 4)
	_add_ring(pos, GOLD_LIGHT, 30.0, 150.0 + 40.0 * lvl, 10.0, 0.55, 0.0)
	_add_ring(pos, Color("ff6fa8"), 20.0, 110.0 + 30.0 * lvl, 7.0, 0.5, 0.08)
	var stars := 10 + 5 * lvl
	for i in stars:
		var a := TAU * float(i) / float(stars) + _rng.randf() * 0.2
		var col: Color = FESTIVE[i % FESTIVE.size()]
		_emit(pos, Vector2(cos(a), sin(a)) * _rng.randf_range(260.0, 420.0 + 60.0 * lvl), K_STAR, col, _rng.randf_range(10.0, 15.0), _rng.randf_range(0.7, 1.0), 380.0, 1.8, F_GLOW | F_POP)
	for i in 6 + 2 * lvl:
		var a2 := _rng.randf() * TAU
		_emit(pos, Vector2(cos(a2), sin(a2)) * _rng.randf_range(80.0, 220.0), K_SPARKLE, Color.WHITE, _rng.randf_range(8.0, 14.0), _rng.randf_range(0.5, 0.8), 0.0, 2.0, F_GLOW | F_TWINKLE)
	_emit(pos, Vector2.ZERO, K_CIRCLE, Color(1, 1, 0.9, 0.7), 50.0 + 10.0 * lvl, 0.2, 0.0, 0.0, F_GLOW | F_KEEP)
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
	_emit(pos, Vector2.ZERO, K_CIRCLE, Color(1, 1, 1, 0.9), 90.0, 0.22, 0.0, 0.0, F_GLOW | F_KEEP)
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


## Hazard brushed past: snappy white/cyan whoosh — thin shockwave, outward speed lines, two glints.
func near_miss(pos: Vector2) -> void:
	var cyan := Color("bff8ff")
	_add_ring(pos, Color(1, 1, 1, 0.95), 18.0, 74.0, 5.0, 0.24, 0.0)
	_add_ring(pos, Color(cyan, 0.7), 10.0, 108.0, 3.0, 0.32, 0.05)
	var base := _rng.randf() * TAU
	for i in 9:
		var a := base + TAU * float(i) / 9.0 + _rng.randf_range(-0.15, 0.15)
		var d := Vector2(cos(a), sin(a))
		_emit(pos + d * 26.0, d * _rng.randf_range(620.0, 880.0), K_STREAK, cyan if i % 2 == 0 else Color.WHITE, _rng.randf_range(3.0, 4.5), _rng.randf_range(0.16, 0.24), 0.0, 6.0, F_GLOW)
	for i in 3:
		var a2 := _rng.randf() * TAU
		_emit(pos + Vector2(cos(a2), sin(a2)) * _rng.randf_range(20.0, 46.0), Vector2(0, -40), K_SPARKLE, Color.WHITE, _rng.randf_range(10.0, 15.0), _rng.randf_range(0.3, 0.42), 0.0, 1.0, F_GLOW | F_POP | F_KEEP)
	_emit(pos, Vector2.ZERO, K_CIRCLE, Color(0.85, 1.0, 1.0, 0.5), 30.0, 0.1, 0.0, 0.0, F_GLOW | F_KEEP)


## Squish dash launch: directional shockwave, speed lines + goo spray behind, flash at the origin.
func dash_burst(pos: Vector2, dir: Vector2, color: Color) -> void:
	var d := dir.normalized() if dir.length_squared() > 0.0001 else Vector2.UP
	var back := -d
	var ang := d.angle()
	# squashed ring perpendicular to the dash direction + a round echo
	_add_ring(pos, Color(1, 1, 1, 0.95), 20.0, 120.0, 9.0, 0.3, 0.0, ang, 0.42)
	_add_ring(pos + back * 18.0, Color(color.lightened(0.35), 0.85), 14.0, 90.0, 6.0, 0.36, 0.06)
	for i in 12:
		var a := back.angle() + _rng.randf_range(-0.42, 0.42)
		var off := Vector2(-sin(ang), cos(ang)) * _rng.randf_range(-34.0, 34.0)
		_emit(pos + off, Vector2(cos(a), sin(a)) * _rng.randf_range(700.0, 1150.0), K_STREAK, Color.WHITE if i % 3 == 0 else color.lightened(0.45), _rng.randf_range(3.5, 6.0), _rng.randf_range(0.18, 0.28), 0.0, 5.0, F_GLOW)
	for i in 10:
		var a2 := back.angle() + _rng.randf_range(-0.8, 0.8)
		_emit(pos + back * 10.0, Vector2(cos(a2), sin(a2)) * _rng.randf_range(220.0, 520.0), K_GOO, color.lightened(_rng.randf_range(-0.05, 0.25)), _rng.randf_range(4.5, 8.5), _rng.randf_range(0.35, 0.55), 700.0, 2.0, 0)
	_emit(pos, Vector2.ZERO, K_CIRCLE, Color(1, 1, 1, 0.75), 46.0, 0.12, 0.0, 0.0, F_GLOW | F_KEEP)


## Breakable / fever smash: impact frame (white flash + radial impact lines), double shockwave, debris.
## Rapid repeated smashes (fever plough-through) get a lighter variant so the budget stays flat.
func smash(pos: Vector2, color: Color) -> void:
	_smash_heat += 1.0
	var lite := _smash_heat > 2.5
	var tiny := _smash_heat > 6.0
	_emit(pos, Vector2.ZERO, K_CIRCLE, Color(1, 1, 1, 1.0), 70.0, 0.09, 0.0, 0.0, F_GLOW | F_KEEP)
	_add_ring(pos, Color.WHITE, 24.0, 118.0, 14.0, 0.26, 0.0)
	if not lite:
		_add_ring(pos, color.lightened(0.3), 16.0, 165.0, 8.0, 0.4, 0.06)
	var base := _rng.randf() * TAU
	var ns := 0 if tiny else (6 if lite else 12)
	for i in ns:
		var a := base + TAU * float(i) / float(ns)
		var dv := Vector2(cos(a), sin(a))
		_emit(pos + dv * 34.0, dv * _rng.randf_range(900.0, 1300.0), K_STREAK, Color.WHITE, _rng.randf_range(4.5, 7.0), _rng.randf_range(0.12, 0.18), 0.0, 7.0, F_GLOW)
	for i in (4 if tiny else (5 if lite else 12)):
		var a2 := _rng.randf() * TAU
		var c := color if i % 3 != 0 else color.lightened(0.4)
		_emit(pos, Vector2(cos(a2), sin(a2)) * _rng.randf_range(240.0, 560.0) + Vector2(0, -160), K_CHUNK, c, _rng.randf_range(7.0, 13.0), _rng.randf_range(0.6, 0.9), 1300.0, 0.8, F_POP)
	for i in (0 if tiny else (1 if lite else 6)):
		var a3 := _rng.randf() * TAU
		_emit(pos, Vector2(cos(a3), sin(a3)) * _rng.randf_range(120.0, 300.0), K_STAR, GOLD_LIGHT if i % 2 == 0 else Color.WHITE, _rng.randf_range(8.0, 12.0), _rng.randf_range(0.45, 0.65), 200.0, 2.4, F_GLOW | F_POP)


## Zone change: a curtain of sparkles sweeps down the screen + a big soft shockwave from the centre.
func zone_transition(color: Color) -> void:
	var c := bounds.get_center()
	_add_ring(c, Color(color.lightened(0.5), 0.9), 40.0, bounds.size.y * 0.55, 14.0, 0.8, 0.0)
	_add_ring(c, Color(1, 1, 1, 0.7), 20.0, bounds.size.y * 0.4, 8.0, 0.7, 0.12)
	var rows := 9
	for r in rows:
		_queue(0.05 * float(r), _zone_row.bind(color, float(r) / float(rows - 1)))


func _zone_row(color: Color, k: float) -> void:
	var y := bounds.position.y + bounds.size.y * k
	var n := 7
	for i in n:
		var x := bounds.position.x + bounds.size.x * (float(i) + _rng.randf_range(0.1, 0.9)) / float(n)
		var c := Color.WHITE if i % 3 == 0 else color.lightened(_rng.randf_range(0.2, 0.6))
		_emit(Vector2(x, y + _rng.randf_range(-30.0, 30.0)), Vector2(_rng.randf_range(-30, 30), _rng.randf_range(60.0, 160.0)), K_SPARKLE, c, _rng.randf_range(8.0, 15.0), _rng.randf_range(0.5, 0.8), 0.0, 1.5, F_GLOW | F_TWINKLE | F_POP)


## Fever aura around a blob. Call every frame while fever is active, once per blob (the k-th call in a
## frame drives aura slot k, up to MAX_AURAS): it only stores 3 numbers (no allocation, no particles per
## call); ~9 sprites per aura are drawn and one golden spark per aura is emitted every 0.09 s.
## Fades out by itself ~0.15 s after the calls stop.
func fever_aura(pos: Vector2, radius: float) -> void:
	var k := _aura_calls
	if k >= MAX_AURAS:
		return
	_aura_calls = k + 1
	_aura_pos[k] = pos
	_aura_r[k] = radius
	_aura_ttl[k] = 0.15


func clear() -> void:
	_life.fill(0.0)
	_alive = 0
	_head = 0
	_rings.clear()
	_splats.clear()
	_texts.clear()
	_pending.clear()
	_aura_ttl.fill(0.0)
	_aura_al.fill(0.0)
	_aura_a = 0.0
	queue_redraw()
	_glow.queue_redraw()
	_text.queue_redraw()


## Number of live particles (<= MAX_PARTICLES).
func particle_count() -> int:
	return _alive


func is_idle() -> bool:
	return _alive == 0 and _rings.is_empty() and _splats.is_empty() and _texts.is_empty() and _pending.is_empty() and _aura_a <= 0.0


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
	_emit(pos, Vector2.ZERO, K_CIRCLE, Color(c.lightened(0.6), 0.8), 26.0 * m, 0.14, 0.0, 0.0, F_GLOW | F_KEEP)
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
	# quality scaler: low keeps 2 of 5, medium 3 of 4 (deterministic so effects keep their shape)
	if not (flags & F_KEEP):
		var q: int = Tuning.quality
		_emit_ctr += 1
		if q <= 0 and _emit_ctr % 5 >= 2:
			return
		if q == 1 and _emit_ctr % 4 == 3:
			return
	var i := _alive
	if i >= MAX_PARTICLES:
		# full: recycle round-robin
		i = _head
		_head = (_head + 1) % MAX_PARTICLES
	else:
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
	_spin[i] = _rng.randf_range(-7.0, 7.0) if kind == K_CONFETTI or kind == K_SQUARE or kind == K_CHUNK else _rng.randf_range(-3.0, 3.0)
	_seed[i] = _rng.randf() * TAU
	_dirty = true


func _add_ring(p: Vector2, c: Color, r0: float, r1: float, w: float, life: float, delay: float, rot: float = 0.0, sq: float = 1.0) -> void:
	if _rings.size() >= MAX_RINGS:
		_rings.pop_front()
	_rings.append({"p": p, "c": c, "r0": r0, "r1": r1, "w": w, "life": life, "max": life, "delay": delay, "rot": rot, "sq": sq})
	_dirty = true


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
	_dirty = true


## Swap-remove: the last live particle moves into slot i.
func _kill(i: int) -> void:
	var last := _alive - 1
	if i != last:
		_pos[i] = _pos[last]
		_vel[i] = _vel[last]
		_life[i] = _life[last]
		_max[i] = _max[last]
		_size[i] = _size[last]
		_rot[i] = _rot[last]
		_spin[i] = _spin[last]
		_grav[i] = _grav[last]
		_drag[i] = _drag[last]
		_seed[i] = _seed[last]
		_col[i] = _col[last]
		_kind[i] = _kind[last]
		_flags[i] = _flags[last]
	_life[last] = 0.0
	_alive = last


func _queue(t: float, cb: Callable) -> void:
	if _pending.size() < 24:
		_pending.append([t, cb])


# =============================================================================================== update

func _process(frame_delta: float) -> void:
	# clamp so a hitch (shader compile, GC) never skips whole effects
	var delta := minf(frame_delta, 0.05)
	_t += delta
	_glow.visible = Tuning.quality > 0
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
	if _smash_heat > 0.0:
		_smash_heat = maxf(_smash_heat - delta * 3.0, 0.0)
	# fever aura: state only; one golden spark per aura at a fixed rate
	_aura_calls = 0
	if _aura_a > 0.0 or _aura_ttl[0] > 0.0 or _aura_ttl[1] > 0.0 or _aura_ttl[2] > 0.0:
		var amax := 0.0
		for k in MAX_AURAS:
			var al := _aura_al[k]
			if _aura_ttl[k] > 0.0:
				_aura_ttl[k] -= delta
				al = minf(al + delta * 5.0, 1.0)
				_aura_emit[k] -= delta
				if _aura_emit[k] <= 0.0:
					_aura_emit[k] = 0.09 if Tuning.quality > 0 else 0.2
					var a := _rng.randf() * TAU
					var c: Color = GOLD_LIGHT if _rng.randf() < 0.6 else Color.from_hsv(_rng.randf(), 0.5, 1.0)
					_emit(_aura_pos[k] + Vector2(cos(a), sin(a)) * _aura_r[k] * 0.9, Vector2(cos(a) * 40.0, -_rng.randf_range(90.0, 170.0)), K_SPARKLE, c, _rng.randf_range(6.0, 10.0), 0.5, 0.0, 1.0, F_GLOW | F_TWINKLE | F_KEEP)
			elif al > 0.0:
				al = maxf(al - delta * 6.0, 0.0)
			_aura_al[k] = al
			amax = maxf(amax, al)
		_aura_a = amax
		_dirty = true
	if _alive > 0:
		var i := 0
		while i < _alive:
			var l := _life[i] - delta
			if l <= 0.0:
				if _flags[i] & F_POP_END:
					_add_ring(_pos[i], Color(_col[i], 0.8), _size[i] * 0.6, _size[i] * 1.8, 2.0, 0.18, 0.0)
				_kill(i)
				continue
			_life[i] = l
			var v := _vel[i]
			v.y += _grav[i] * delta
			v *= maxf(0.0, 1.0 - _drag[i] * delta)
			var p := _pos[i] + v * delta
			if _flags[i] & F_SWAY:
				p.x += sin(_t * 6.0 + _seed[i]) * 40.0 * delta
			_pos[i] = p
			_vel[i] = v
			_rot[i] += _spin[i] * delta
			i += 1
		_dirty = true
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
	# redraw only while something is (or just stopped being) visible
	var busy := _alive > 0 or not _rings.is_empty() or not _splats.is_empty() or _aura_a > 0.0
	if busy or _dirty:
		queue_redraw()
		_glow.queue_redraw()
	if not _texts.is_empty() or _dirty:
		_text.queue_redraw()
	_dirty = busy or not _texts.is_empty()


# =============================================================================================== draw

func _scale_of(i: int) -> float:
	var k := 1.0 - _life[i] / _max[i]
	var s := 1.0 - smoothstep(0.55, 1.0, k)
	if _flags[i] & F_POP:
		# ease-out-back pop-in with a little overshoot
		s *= 0.25 + 0.75 * U.ease_out_back(k / 0.16, 2.6)
	return maxf(s, 0.0)


func _alpha_of(i: int) -> float:
	var k := 1.0 - _life[i] / _max[i]
	var a := 1.0 - smoothstep(0.6, 1.0, k)
	if _flags[i] & F_TWINKLE:
		a *= 0.55 + 0.45 * sin(_t * 30.0 + _seed[i] * 5.0)
	return a


func _draw() -> void:
	var tex := U.atlas()
	if tex == null:
		return
	# splats under particles
	for s in _splats:
		if s.delay > 0.0:
			continue
		var k: float = 1.0 - s.life / s.max
		var grow := U.ease_out_back(k / 0.14, 2.2)
		var sc := (0.4 + 0.6 * grow) * (1.0 - 0.35 * smoothstep(0.5, 1.0, k))
		var a := 1.0 - smoothstep(0.55, 1.0, k)
		var c: Color = s.c
		var shade := Color(c.darkened(0.22), a * 0.9)
		var body := Color(c, a * 0.95)
		var blobs: PackedVector3Array = s.blobs
		var sp: Vector2 = s.p
		for b in blobs:
			U.spr(self, tex, B.DISC, sp + Vector2(b.x, b.y) * sc + Vector2(0, 2.0), b.z * sc, shade)
		for b in blobs:
			U.spr(self, tex, B.DISC, sp + Vector2(b.x, b.y) * sc, b.z * sc * 0.92, body)
		var b0 := blobs[0]
		U.spr(self, tex, B.DISC, sp + Vector2(-0.3, -0.35) * b0.z * sc, b0.z * sc * 0.28, Color(1, 1, 1, a * 0.55))
	if _alive > 0:
		for i in _alive:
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
					U.spr(self, tex, B.DISC, p, r, c)
					if r > 4.5 and r < 26.0:
						U.spr(self, tex, B.DISC, p + Vector2(-0.32, -0.32) * r, r * 0.32, Color(1, 1, 1, c.a * 0.5))
				K_GOO:
					var v := _vel[i]
					var st := 1.0 + clampf(v.length() / 700.0, 0.0, 1.1)
					U.spr_xf(self, tex, B.DISC, p, v.angle(), r * st, r / sqrt(st), c)
					U.spr(self, tex, B.DISC, p + Vector2(-0.25, -0.3) * r, r * 0.3, Color(1, 1, 1, c.a * 0.5))
				K_SPARK:
					var tail := _vel[i] * 0.045
					var tl := tail.length()
					U.spr_xf(self, tex, B.STREAK, p - tail * 0.5, tail.angle(), tl * 0.5 + r, maxf(r * 1.4, 2.0), c)
					U.spr(self, tex, B.DISC, p, maxf(r * 0.32, 1.0), Color(1, 1, 1, c.a))
				K_STAR:
					U.spr_xf(self, tex, B.STAR, p, _rot[i], r, r, c)
					U.spr_xf(self, tex, B.STAR, p + Vector2(-0.08, -0.12) * r, _rot[i], r * 0.42, r * 0.42, Color(1, 1, 1, c.a * 0.55))
				K_HEART:
					U.spr_xf(self, tex, B.HEART, p, sin(_t * 4.0 + _seed[i]) * 0.25, r, r, c)
					U.spr(self, tex, B.DISC, p + Vector2(-0.38, -0.3) * r, r * 0.2, Color(1, 1, 1, c.a * 0.65))
				K_CONFETTI:
					var flip := cos(_t * 9.0 + _seed[i] * 3.0)
					U.spr_xf(self, tex, B.SQUARE, p, _rot[i], r * 0.55, r * 0.32 * maxf(absf(flip), 0.12), c if flip > 0.0 else Color(c.darkened(0.25), c.a))
				K_BUBBLE:
					U.spr(self, tex, B.BUBBLE, p, r, Color(c.lightened(0.2), c.a * 0.95))
				K_SQUARE:
					U.spr_xf(self, tex, B.SQUARE, p, _rot[i], r, r, c)
				K_SPARKLE:
					U.spr_xf(self, tex, B.SPARKLE, p, _rot[i] * 0.3, r, r, c)
				K_STREAK:
					var vs := _vel[i]
					var ln := clampf(vs.length() * 0.06, r * 2.0, 140.0)
					U.spr_xf(self, tex, B.STREAK, p, vs.angle(), ln, maxf(r * 2.0, 2.5), c)
				K_CHUNK:
					U.spr_xf(self, tex, B.CHUNK, p, _rot[i], r, r * 0.85, c)
	# rings: crisp shockwaves with an ease-out-cubic expansion
	for rg in _rings:
		if rg.delay > 0.0:
			continue
		var k: float = 1.0 - rg.life / rg.max
		var e := 1.0 - pow(1.0 - k, 3.0)
		var rad: float = lerpf(rg.r0, rg.r1, e)
		var w: float = maxf(rg.w * (1.0 - k * 0.85), 1.0)
		var c: Color = rg.c
		c.a *= pow(1.0 - k, 1.3)
		U.ring_spr(self, tex, rg.p, rad, w, c, rg.rot, rg.sq)


func _draw_text() -> void:
	if _texts.is_empty():
		return
	var f := UiKit.font(700)
	for tx in _texts:
		var k: float = 1.0 - tx.life / tx.max
		# squash & stretch pop: ease-out-back scale + a damped jelly wobble between x and y
		var g := clampf(k / 0.22, 0.0, 1.0)
		var base := 0.35 + 0.65 * U.ease_out_back(g, 2.4)
		var wob := sin(g * PI * 2.0) * (1.0 - g) * 0.22
		var a := 1.0 - smoothstep(0.65, 1.0, k)
		var fs: int = tx.size
		var w: float = tx.w
		_text.draw_set_transform(tx.p, 0.0, Vector2(base * (1.0 + wob), base * (1.0 - wob)))
		var o := Vector2(-w * 0.5, fs * 0.35)
		var oc: Color = tx.o
		var outline := maxi(4, fs / 6)
		_text.draw_string_outline(f, o + Vector2(0, fs * 0.08), tx.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, outline + 2, Color(0, 0, 0, 0.22 * a))
		_text.draw_string_outline(f, o, tx.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, outline, Color(oc, oc.a * a))
		_text.draw_string(f, o, tx.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(tx.c, (tx.c as Color).a * a))
	_text.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_glow() -> void:
	var tex := U.atlas()
	if tex == null:
		return
	if _alive > 0:
		for i in _alive:
			if not (_flags[i] & F_GLOW):
				continue
			var sc := _scale_of(i)
			var a := _alpha_of(i)
			var kd := _kind[i]
			var r := _size[i] * maxf(sc, 0.3) * (1.6 if kd == K_CIRCLE else (1.4 if kd == K_STREAK else 2.6))
			var c := _col[i]
			if kd == K_STREAK:
				var vs := _vel[i]
				U.spr_xf(_glow, tex, B.GLOW, _pos[i], vs.angle(), clampf(vs.length() * 0.06, r, 150.0), r * 2.0, Color(c, c.a * a * 0.4))
			else:
				U.spr(_glow, tex, B.GLOW, _pos[i], r, Color(c, c.a * a * 0.55))
	for rg in _rings:
		if rg.delay > 0.0:
			continue
		var k: float = 1.0 - rg.life / rg.max
		var e := 1.0 - pow(1.0 - k, 3.0)
		var rad: float = lerpf(rg.r0, rg.r1, e)
		var c: Color = rg.c
		if rg.sq == 1.0:
			U.soft_ring(_glow, tex, rg.p, rad, Color(c, c.a * 0.2 * (1.0 - k)))
	if _aura_a > 0.0:
		_draw_aura(tex)


func _draw_aura(tex: Texture2D) -> void:
	var beat := 0.5 + 0.5 * sin(_t * 9.0)
	var n := 6 if Tuning.quality > 0 else 3
	for k in MAX_AURAS:
		var a := _aura_al[k]
		if a <= 0.0:
			continue
		var r := _aura_r[k]
		var p := _aura_pos[k]
		U.spr(_glow, tex, B.GLOW, p, r * (2.1 + 0.15 * beat), Color(1.0, 0.82, 0.3, 0.42 * a))
		U.soft_ring(_glow, tex, p, r * (1.12 + 0.06 * beat), Color(1.0, 0.92, 0.55, 0.5 * a))
		for i in n:
			var ang := _t * 2.6 + TAU * float(i) / float(n) + float(k) * 0.5
			var rr := r * (1.25 + 0.12 * sin(_t * 4.0 + float(i)))
			var c := Color.from_hsv(fposmod(_t * 0.35 + float(i) / float(n), 1.0), 0.55, 1.0, 0.85 * a)
			U.spr_xf(_glow, tex, B.SPARKLE, p + Vector2(cos(ang), sin(ang)) * rr, ang, 9.0, 9.0, c)
