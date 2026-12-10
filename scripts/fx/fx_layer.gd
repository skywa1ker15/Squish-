class_name FxLayer
extends Node2D
## Pooled particle / ring / splat / floating-text effects drawn in screen space.
## Particles live densely packed in fixed packed arrays (slots 0.._alive-1, swap-remove on death), so the
## update and both draw loops only touch LIVE particles (a fever aura with ~6 sparks costs ~6 iterations,
## not MAX_PARTICLES). When full, slots are recycled round-robin.
## Draw-call budget: every shape is a sprite from ONE baked atlas texture, so this node (normal blend:
## splats, particles, rings) is one batch, the additive "Glow" child is one batch and the "Text" child
## (font texture) is one more. Tuning.quality: 0 = ~40 % particles and no glow pass, 1 = ~70 %.
## Per-frame effects (fever_aura, shield_bubble, magnet_field, ghost_trail) follow the slot pattern: the k-th
## call in a frame drives slot k (one per blob), only a few numbers are stored (no allocation), they are drawn
## from state and fade out by themselves ~0.15 s after the calls stop. coin_fly() uses its own dense pool.

const U := preload("res://scripts/fx/fx_util.gd")
const B := preload("res://scripts/fx/atlas_baker.gd")

const MAX_PARTICLES := 350
const MAX_RINGS := 28
const MAX_SPLATS := 22
const MAX_TEXTS := 18
const MAX_AURAS := 3       ## fever_aura() slots (one per blob; the k-th call in a frame -> slot k)
const MAX_SLOTS := 3       ## shield_bubble / magnet_field / ghost_trail slots (same pattern)
const GHOST_N := 7         ## ghost_trail echoes per slot
const MAX_COINS := 48

enum { K_CIRCLE, K_STAR, K_GOO, K_SPARK, K_HEART, K_CONFETTI, K_BUBBLE, K_SQUARE, K_SPARKLE, K_STREAK, K_CHUNK,
	K_FLARE, K_RAY, K_SMOKE, K_COIN }
const KIND_IDS := {
	"circle": K_CIRCLE, "star": K_STAR, "goo": K_GOO, "spark": K_SPARK, "heart": K_HEART,
	"confetti": K_CONFETTI, "bubble": K_BUBBLE, "square": K_SQUARE, "sparkle": K_SPARKLE,
	"streak": K_STREAK, "chunk": K_CHUNK, "flare": K_FLARE, "ray": K_RAY, "smoke": K_SMOKE, "coin": K_COIN,
}
# flags
const F_GLOW := 1          ## soft additive halo
const F_POP := 2           ## scale in quickly (pop) instead of starting full size
const F_SWAY := 4          ## sideways sine sway (hearts, bubbles)
const F_POP_END := 8       ## spawn a tiny ring when it dies (bubbles)
const F_TWINKLE := 16      ## flickering alpha
const F_KEEP := 32         ## never culled by the quality scaler (single key particles: flashes)
const F_GLOW_ONLY := 64    ## drawn only by the additive pass (soft flashes, flares, light rays)
const F_GROW := 128        ## grows over its life instead of shrinking (smoke puffs, rays)

const FESTIVE := [Color("ff6fa8"), Color("ffd23f"), Color("3fd8b4"), Color("5ab8ff"), Color("a27bff"), Color("ff8a65")]
const GOLD := Color("ffd23f")
const GOLD_LIGHT := Color("fff1a8")
const SHIELD_COL := Color("8ff0ff")
const MAGNET_A := Color("ff5f9e")
const MAGNET_B := Color("6fe2ff")

signal coin_arrived(pos: Vector2)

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
var _last_slot := -1      # slot written by the last _emit (-1: culled by the quality scaler)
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

# shield_bubble / magnet_field / ghost_trail slots (state only, drawn every frame while fading)
var _sh_pos := PackedVector2Array()
var _sh_r := PackedFloat32Array()
var _sh_str := PackedFloat32Array()
var _sh_ttl := PackedFloat32Array()
var _sh_al := PackedFloat32Array()
var _sh_calls := 0
var _mg_pos := PackedVector2Array()
var _mg_r := PackedFloat32Array()
var _mg_ttl := PackedFloat32Array()
var _mg_al := PackedFloat32Array()
var _mg_calls := 0
var _gh_pos := PackedVector2Array()
var _gh_col := PackedColorArray()
var _gh_rad := PackedFloat32Array()
var _gh_ttl := PackedFloat32Array()
var _gh_al := PackedFloat32Array()
var _gh_acc := PackedFloat32Array()
var _gh_hist := PackedVector2Array()     # MAX_SLOTS * GHOST_N ring buffers of past positions
var _gh_head := PackedInt32Array()
var _gh_fill := PackedInt32Array()
var _gh_calls := 0
var _slots_a := 0.0                      # max fade over all shield / magnet / ghost slots

# coin_fly pool (dense, swap-remove)
var _cn := 0
var _cn_p0 := PackedVector2Array()
var _cn_p1 := PackedVector2Array()
var _cn_p2 := PackedVector2Array()
var _cn_t := PackedFloat32Array()
var _cn_dur := PackedFloat32Array()
var _cn_delay := PackedFloat32Array()
var _cn_spin := PackedFloat32Array()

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
	# (packed arrays are value types: resize each member directly)
	_sh_r = _zeros(MAX_SLOTS)
	_sh_str = _zeros(MAX_SLOTS)
	_sh_ttl = _zeros(MAX_SLOTS)
	_sh_al = _zeros(MAX_SLOTS)
	_mg_r = _zeros(MAX_SLOTS)
	_mg_ttl = _zeros(MAX_SLOTS)
	_mg_al = _zeros(MAX_SLOTS)
	_gh_rad = _zeros(MAX_SLOTS)
	_gh_ttl = _zeros(MAX_SLOTS)
	_gh_al = _zeros(MAX_SLOTS)
	_gh_acc = _zeros(MAX_SLOTS)
	_sh_pos.resize(MAX_SLOTS)
	_mg_pos.resize(MAX_SLOTS)
	_gh_pos.resize(MAX_SLOTS)
	_gh_col.resize(MAX_SLOTS)
	_gh_hist.resize(MAX_SLOTS * GHOST_N)
	_gh_head.resize(MAX_SLOTS)
	_gh_fill.resize(MAX_SLOTS)
	_gh_head.fill(0)
	_gh_fill.fill(0)
	_cn_p0.resize(MAX_COINS)
	_cn_p1.resize(MAX_COINS)
	_cn_p2.resize(MAX_COINS)
	_cn_t = _zeros(MAX_COINS)
	_cn_dur = _zeros(MAX_COINS)
	_cn_delay = _zeros(MAX_COINS)
	_cn_spin = _zeros(MAX_COINS)
	_glow = Node2D.new()
	_glow.name = "Glow"
	_glow.material = U.add_material()
	_glow.draw.connect(_draw_glow)
	add_child(_glow)
	_text = Node2D.new()
	_text.name = "Text"
	_text.draw.connect(_draw_text)
	add_child(_text)


static func _zeros(n: int) -> PackedFloat32Array:
	var a := PackedFloat32Array()
	a.resize(n)
	a.fill(0.0)
	return a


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
	# impact frame: soft flash + crisp ring; hard hits add hot sparks along the surface normal
	_emit(pos, Vector2.ZERO, K_CIRCLE, Color(1, 1, 1, 0.35 + 0.2 * minf(amt, 2.0)), 18.0 + 22.0 * amt, 0.11, 0.0, 0.0, F_GLOW | F_GLOW_ONLY | F_KEEP)
	_add_ring(pos + n * 4.0, Color(color.lightened(0.55), 0.85), 8.0, 36.0 + 34.0 * minf(amt, 2.0), 4.0 + 2.0 * minf(amt, 2.0), 0.24, 0.0, n.angle() + PI * 0.5, 0.55)
	if amt >= 0.9:
		for i in int(3 + 2 * amt):
			var a3 := n.angle() + _rng.randf_range(-0.9, 0.9)
			_emit(pos + n * 6.0, Vector2(cos(a3), sin(a3)) * _rng.randf_range(420.0, 720.0), K_SPARK, Color.WHITE if i % 2 == 0 else color.lightened(0.6), _rng.randf_range(3.0, 4.5), _rng.randf_range(0.2, 0.3), 700.0, 2.5, F_GLOW)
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
	# shared base: soft pop flash, tiny crisp ring, a glint -> every effect reads as a clean "pick"
	_emit(pos, Vector2.ZERO, K_CIRCLE, Color(c.lightened(0.6), 0.75), 24.0 * m, 0.13, 0.0, 0.0, F_GLOW | F_GLOW_ONLY | F_KEEP)
	_emit(pos, Vector2.ZERO, K_FLARE, Color(1, 1, 1, 0.9), 26.0 * m, 0.22, 0.0, 0.0, F_GLOW_ONLY | F_KEEP)
	_add_ring(pos, Color(1, 1, 1, 0.9), 5.0, 30.0 * m, 3.0, 0.2, 0.0)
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
		# golden flourish shared by every effect: flare, light rays, double ring, twinkling sparkles
		_emit(pos, Vector2.ZERO, K_FLARE, Color(GOLD_LIGHT, 1.0), 84.0, 0.42, 0.0, 0.0, F_GLOW_ONLY | F_KEEP)
		_rays(pos, GOLD_LIGHT, 6, 90.0, 0.45, _rng.randf() * TAU)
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
	_emit(pos, Vector2.ZERO, K_FLARE, Color(1, 1, 0.9, 1.0), 110.0 + 30.0 * lvl, 0.45, 0.0, 0.0, F_GLOW_ONLY | F_KEEP)
	_rays(pos, GOLD_LIGHT, 6 + 2 * lvl, 160.0 + 50.0 * lvl, 0.6, _rng.randf() * TAU)
	var sb := _rng.randf() * TAU
	for i in 8:
		var a3 := sb + TAU * float(i) / 8.0
		_emit(pos + Vector2(cos(a3), sin(a3)) * 30.0, Vector2(cos(a3), sin(a3)) * _rng.randf_range(900.0, 1200.0), K_STREAK, Color.WHITE, _rng.randf_range(4.0, 5.5), _rng.randf_range(0.16, 0.22), 0.0, 6.0, F_GLOW)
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
	_emit(pos, Vector2.ZERO, K_FLARE, Color(color.lightened(0.7), 1.0), 200.0, 0.5, 0.0, 0.0, F_GLOW_ONLY | F_KEEP)
	for i in 6:
		var a0 := TAU * float(i) / 6.0 + _rng.randf_range(-0.3, 0.3)
		_emit(pos + Vector2(cos(a0), sin(a0)) * 20.0, Vector2(cos(a0), sin(a0)) * _rng.randf_range(60.0, 140.0), K_SMOKE, Color(color.lerp(color2, 0.5).darkened(0.2), 0.42), _rng.randf_range(26.0, 40.0), _rng.randf_range(0.8, 1.1), -40.0, 1.8, F_GROW)
	_queue(0.2, _crackle.bind(pos + Vector2(0, -30), color2.lightened(0.3)))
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
	_emit(pos, Vector2.ZERO, K_FLARE, Color(0.85, 1.0, 1.0, 0.9), 48.0, 0.2, 0.0, 0.0, F_GLOW_ONLY | F_KEEP)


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
	# afterburn: three soft light rays fanning out behind the blob
	for i in 3:
		_emit(pos, Vector2.ZERO, K_RAY, Color(color.lightened(0.5), 0.6), _rng.randf_range(110.0, 150.0), 0.24, 0.0, 0.0, F_GLOW_ONLY | F_GROW | F_KEEP)
		if _last_slot >= 0:
			_rot[_last_slot] = back.angle() + (float(i) - 1.0) * 0.32
			_spin[_last_slot] = 0.0


## Breakable / fever smash: impact frame (white flash + radial impact lines), double shockwave, debris.
## Rapid repeated smashes (fever plough-through) get a lighter variant so the budget stays flat.
func smash(pos: Vector2, color: Color) -> void:
	_smash_heat += 1.0
	var lite := _smash_heat > 2.5
	var tiny := _smash_heat > 6.0
	_emit(pos, Vector2.ZERO, K_CIRCLE, Color(1, 1, 1, 1.0), 70.0, 0.09, 0.0, 0.0, F_GLOW | F_KEEP)
	if not tiny:
		_emit(pos, Vector2.ZERO, K_FLARE, Color(color.lightened(0.6), 1.0), 96.0 if not lite else 64.0, 0.22, 0.0, 0.0, F_GLOW_ONLY | F_KEEP)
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
	_emit(c, Vector2.ZERO, K_FLARE, Color(color.lightened(0.6), 0.7), 320.0, 0.6, 0.0, 0.0, F_GLOW_ONLY | F_KEEP)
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


## Shield bubble around a blob. Per frame, per blob (slot pattern). strength 0..1 (e.g. remaining hits):
## low strength flickers and thins the bubble. Hex-lattice fresnel bubble that wobbles like jelly.
func shield_bubble(pos: Vector2, radius: float, strength: float = 1.0) -> void:
	var k := _sh_calls
	if k >= MAX_SLOTS:
		return
	_sh_calls = k + 1
	_sh_pos[k] = pos
	_sh_r[k] = radius
	_sh_str[k] = clampf(strength, 0.0, 1.0)
	_sh_ttl[k] = 0.15


## Magnet field around a blob. Per frame (slot pattern): contracting rings + inward-flowing field lines.
func magnet_field(pos: Vector2, radius: float) -> void:
	var k := _mg_calls
	if k >= MAX_SLOTS:
		return
	_mg_calls = k + 1
	_mg_pos[k] = pos
	_mg_r[k] = radius
	_mg_ttl[k] = 0.15


## Ghost after-images behind a blob. Per frame (slot pattern): the position is sampled into a small ring
## buffer every 35 ms and GHOST_N translucent echoes are drawn. radius = blob radius (optional).
func ghost_trail(pos: Vector2, color: Color, radius: float = 40.0) -> void:
	var k := _gh_calls
	if k >= MAX_SLOTS:
		return
	_gh_calls = k + 1
	if _gh_ttl[k] <= 0.0 and _gh_al[k] <= 0.0:
		# fresh start: no stale echoes from an older ghost phase
		_gh_fill[k] = 0
	_gh_pos[k] = pos
	_gh_col[k] = color
	_gh_rad[k] = radius
	_gh_ttl[k] = 0.15


## Power-up collected: white flash + flare, double shockwave in the power-up colour, rising sparkles.
func powerup_pickup(pos: Vector2, color: Color) -> void:
	var c := color.lightened(0.15)
	_emit(pos, Vector2.ZERO, K_CIRCLE, Color(1, 1, 1, 0.9), 64.0, 0.16, 0.0, 0.0, F_GLOW | F_GLOW_ONLY | F_KEEP)
	_emit(pos, Vector2.ZERO, K_FLARE, Color(c.lightened(0.5), 1.0), 92.0, 0.4, 0.0, 0.0, F_GLOW_ONLY | F_KEEP)
	_add_ring(pos, Color(1, 1, 1, 0.95), 16.0, 104.0, 10.0, 0.3, 0.0)
	_add_ring(pos, Color(c, 0.9), 10.0, 156.0, 6.0, 0.45, 0.07)
	var n := 12
	for i in n:
		var a := TAU * float(i) / float(n) + _rng.randf_range(-0.12, 0.12)
		_emit(pos, Vector2(cos(a), sin(a)) * _rng.randf_range(240.0, 360.0), K_SPARKLE, Color.WHITE if i % 3 == 0 else c.lightened(0.3), _rng.randf_range(8.0, 12.0), _rng.randf_range(0.4, 0.55), 0.0, 3.2, F_GLOW)
	for i in 6:
		_emit(pos + Vector2(_rng.randf_range(-40.0, 40.0), _rng.randf_range(-10.0, 20.0)), Vector2(_rng.randf_range(-20.0, 20.0), -_rng.randf_range(120.0, 220.0)), K_STAR, c.lightened(0.45), _rng.randf_range(7.0, 10.0), _rng.randf_range(0.55, 0.8), 0.0, 1.4, F_GLOW | F_POP | F_TWINKLE)


## Giant power-up stomp / landing: flat ground shockwave, dust rolling sideways, debris hop.
func giant_stomp(pos: Vector2) -> void:
	var dust := Color("f4e6d0")
	_emit(pos, Vector2.ZERO, K_CIRCLE, Color(1, 1, 1, 0.7), 80.0, 0.12, 0.0, 0.0, F_GLOW | F_GLOW_ONLY | F_KEEP)
	_add_ring(pos, Color(1, 1, 1, 0.95), 30.0, 230.0, 14.0, 0.42, 0.0, 0.0, 0.32)
	_add_ring(pos, Color(dust, 0.75), 20.0, 300.0, 8.0, 0.55, 0.08, 0.0, 0.3)
	for side in [-1.0, 1.0]:
		for i in 5:
			var v := Vector2(side * _rng.randf_range(160.0, 420.0), -_rng.randf_range(10.0, 70.0))
			_emit(pos + Vector2(side * _rng.randf_range(10.0, 50.0), _rng.randf_range(-6.0, 10.0)), v, K_SMOKE, Color(dust, _rng.randf_range(0.45, 0.7)), _rng.randf_range(20.0, 34.0), _rng.randf_range(0.55, 0.85), -40.0, 2.6, F_GROW)
	for i in 8:
		var a := -PI * 0.5 + _rng.randf_range(-1.0, 1.0)
		_emit(pos, Vector2(cos(a), sin(a)) * _rng.randf_range(260.0, 520.0), K_CHUNK, dust.darkened(_rng.randf_range(0.05, 0.3)), _rng.randf_range(5.0, 10.0), _rng.randf_range(0.55, 0.8), 1500.0, 0.6, F_POP)
	for i in 6:
		var side2 := -1.0 if i % 2 == 0 else 1.0
		_emit(pos + Vector2(side2 * 30.0, 0.0), Vector2(side2 * _rng.randf_range(700.0, 1000.0), _rng.randf_range(-40.0, 10.0)), K_STREAK, Color.WHITE, _rng.randf_range(3.5, 5.0), _rng.randf_range(0.16, 0.24), 0.0, 6.0, F_GLOW)


## Star earned (adventure): a big golden star pops with light rays, rings and twinkling mini stars.
func star_burst(pos: Vector2, color: Color = GOLD) -> void:
	var c := color
	_emit(pos, Vector2.ZERO, K_CIRCLE, Color(1, 1, 0.9, 0.85), 70.0, 0.18, 0.0, 0.0, F_GLOW | F_GLOW_ONLY | F_KEEP)
	_emit(pos, Vector2.ZERO, K_STAR, c.lightened(0.15), 44.0, 0.75, 0.0, 0.0, F_GLOW | F_POP | F_KEEP)
	_emit(pos, Vector2.ZERO, K_FLARE, Color(GOLD_LIGHT, 1.0), 120.0, 0.5, 0.0, 0.0, F_GLOW_ONLY | F_KEEP)
	_rays(pos, c.lightened(0.4), 10, 150.0, 0.6, _rng.randf() * TAU)
	_add_ring(pos, Color(1, 1, 1, 0.95), 20.0, 120.0, 10.0, 0.35, 0.0)
	_add_ring(pos, Color(c, 0.85), 12.0, 170.0, 6.0, 0.5, 0.08)
	var n := 14
	for i in n:
		var a := TAU * float(i) / float(n) + _rng.randf_range(-0.1, 0.1)
		var col := c.lightened(0.2) if i % 2 == 0 else Color.WHITE
		_emit(pos, Vector2(cos(a), sin(a)) * _rng.randf_range(260.0, 400.0), K_STAR, col, _rng.randf_range(8.0, 12.0), _rng.randf_range(0.5, 0.75), 300.0, 2.4, F_GLOW | F_POP)
	for i in 6:
		var a2 := _rng.randf() * TAU
		_emit(pos + Vector2(cos(a2), sin(a2)) * _rng.randf_range(30.0, 70.0), Vector2(0, -30), K_SPARKLE, Color.WHITE, _rng.randf_range(9.0, 14.0), _rng.randf_range(0.5, 0.8), 0.0, 1.0, F_GLOW | F_TWINKLE | F_POP)


## Finish line crossed at screen y: a light seam zips across, rings pop left -> right, confetti cannons fire
## from both screen edges.
func finish_line_burst(y: float) -> void:
	var x0 := bounds.position.x
	var w := bounds.size.x
	var mid := Vector2(x0 + w * 0.5, y)
	_emit(mid, Vector2.ZERO, K_CIRCLE, Color(1, 1, 1, 0.8), 90.0, 0.16, 0.0, 0.0, F_GLOW | F_GLOW_ONLY | F_KEEP)
	# light seam zipping out to both edges
	for i in 8:
		var dir := -1.0 if i % 2 == 0 else 1.0
		var x := mid.x + dir * float(i / 2) * w * 0.08
		_emit(Vector2(x, y + _rng.randf_range(-3.0, 3.0)), Vector2(dir * _rng.randf_range(1700.0, 2300.0), 0.0), K_STREAK, Color.WHITE if i < 4 else GOLD_LIGHT, _rng.randf_range(5.0, 7.0), _rng.randf_range(0.3, 0.42), 0.0, 0.0, F_GLOW | F_KEEP)
	for i in 5:
		var x := x0 + w * (0.1 + 0.2 * float(i))
		_queue(0.04 * float(i), _finish_pop.bind(Vector2(x, y), FESTIVE[i % FESTIVE.size()]))
	_confetti_cone(Vector2(x0 - 10.0, y), 26, 900.0, -PI * 0.3, 0.35)
	_confetti_cone(Vector2(x0 + w + 10.0, y), 26, 900.0, -PI * 0.7, 0.35)
	for i in 10:
		var p := Vector2(x0 + w * _rng.randf(), y + _rng.randf_range(-16.0, 16.0))
		_emit(p, Vector2(_rng.randf_range(-40.0, 40.0), -_rng.randf_range(60.0, 180.0)), K_SPARKLE, Color.WHITE if i % 2 == 0 else GOLD_LIGHT, _rng.randf_range(9.0, 14.0), _rng.randf_range(0.5, 0.8), 0.0, 1.2, F_GLOW | F_TWINKLE | F_POP)


func _finish_pop(p: Vector2, c: Color) -> void:
	_add_ring(p, Color(c.lightened(0.35), 0.95), 8.0, 70.0, 6.0, 0.32, 0.0)
	_emit(p, Vector2.ZERO, K_FLARE, Color(1, 1, 1, 0.9), 54.0, 0.28, 0.0, 0.0, F_GLOW_ONLY | F_KEEP)
	for i in 5:
		var a := -PI * 0.5 + _rng.randf_range(-1.2, 1.2)
		_emit(p, Vector2(cos(a), sin(a)) * _rng.randf_range(200.0, 340.0), K_STAR, c.lightened(0.2), _rng.randf_range(7.0, 10.0), _rng.randf_range(0.45, 0.7), 500.0, 1.8, F_GLOW | F_POP)


## Boss takes a hit: impact flash + flare, crisp double ring, hot sparks and debris in the boss colour.
func boss_hit(pos: Vector2, color: Color) -> void:
	_emit(pos, Vector2.ZERO, K_CIRCLE, Color(1, 1, 1, 1.0), 76.0, 0.1, 0.0, 0.0, F_GLOW | F_KEEP)
	_emit(pos, Vector2.ZERO, K_FLARE, Color(color.lightened(0.6), 1.0), 110.0, 0.3, 0.0, 0.0, F_GLOW_ONLY | F_KEEP)
	_add_ring(pos, Color.WHITE, 22.0, 130.0, 14.0, 0.26, 0.0)
	_add_ring(pos, Color(color.lightened(0.3), 0.9), 14.0, 180.0, 7.0, 0.42, 0.06)
	var base := _rng.randf() * TAU
	for i in 10:
		var a := base + TAU * float(i) / 10.0 + _rng.randf_range(-0.12, 0.12)
		var d := Vector2(cos(a), sin(a))
		_emit(pos + d * 20.0, d * _rng.randf_range(520.0, 900.0), K_SPARK, Color.WHITE if i % 2 == 0 else color.lightened(0.5), _rng.randf_range(4.0, 6.0), _rng.randf_range(0.3, 0.45), 600.0, 2.2, F_GLOW)
	for i in 8:
		var a2 := _rng.randf() * TAU
		_emit(pos, Vector2(cos(a2), sin(a2)) * _rng.randf_range(220.0, 480.0) + Vector2(0, -120), K_CHUNK, color if i % 3 != 0 else color.lightened(0.35), _rng.randf_range(7.0, 12.0), _rng.randf_range(0.55, 0.8), 1300.0, 0.8, F_POP)


## Boss defeated: a chain of 6 explosions across the body, then a huge final blast with light rays, smoke,
## goo, debris and confetti (~1.2 s).
func boss_explode(pos: Vector2, color: Color) -> void:
	boss_hit(pos, color)
	for j in 6:
		var a := TAU * float(j) / 6.0 + _rng.randf_range(-0.4, 0.4)
		var off := Vector2(cos(a), sin(a)) * _rng.randf_range(50.0, 120.0)
		_queue(0.12 + 0.12 * float(j), _boss_pop.bind(pos + off, color))
	_queue(0.95, _boss_final.bind(pos, color))


func _boss_pop(p: Vector2, c: Color) -> void:
	_emit(p, Vector2.ZERO, K_FLARE, Color(1, 0.95, 0.8, 1.0), 80.0, 0.25, 0.0, 0.0, F_GLOW_ONLY | F_KEEP)
	_add_ring(p, Color(c.lightened(0.4), 0.9), 10.0, 90.0, 8.0, 0.3, 0.0)
	for i in 4:
		var a := _rng.randf() * TAU
		_emit(p, Vector2(cos(a), sin(a)) * _rng.randf_range(40.0, 120.0), K_SMOKE, Color(c.darkened(0.45), 0.55), _rng.randf_range(18.0, 28.0), _rng.randf_range(0.6, 0.9), -60.0, 2.0, F_GROW)
	for i in 6:
		var a2 := _rng.randf() * TAU
		_emit(p, Vector2(cos(a2), sin(a2)) * _rng.randf_range(300.0, 600.0), K_SPARK, GOLD_LIGHT if i % 2 == 0 else Color.WHITE, _rng.randf_range(3.5, 5.5), _rng.randf_range(0.3, 0.45), 500.0, 2.2, F_GLOW)


func _boss_final(p: Vector2, c: Color) -> void:
	_emit(p, Vector2.ZERO, K_CIRCLE, Color(1, 1, 1, 0.8), 80.0, 0.12, 0.0, 0.0, F_GLOW | F_KEEP)
	_emit(p, Vector2.ZERO, K_CIRCLE, Color(1, 0.97, 0.9, 0.9), 170.0, 0.3, 0.0, 0.0, F_GLOW | F_GLOW_ONLY | F_KEEP)
	_emit(p, Vector2.ZERO, K_FLARE, Color(1, 1, 0.92, 1.0), 300.0, 0.6, 0.0, 0.0, F_GLOW_ONLY | F_KEEP)
	_rays(p, GOLD_LIGHT, 14, 420.0, 0.9, _rng.randf() * TAU)
	_add_ring(p, Color.WHITE, 40.0, 420.0, 18.0, 0.6, 0.0)
	_add_ring(p, Color(c.lightened(0.3), 0.9), 30.0, 330.0, 12.0, 0.7, 0.08)
	_add_ring(p, Color(GOLD, 0.85), 20.0, 250.0, 8.0, 0.75, 0.16)
	for i in 40:
		var a := _rng.randf() * TAU
		var col := c.lightened(_rng.randf_range(-0.1, 0.25))
		_emit(p, Vector2(cos(a), sin(a)) * _rng.randf_range(300.0, 1000.0), K_GOO if i % 2 == 0 else K_CHUNK, col, _rng.randf_range(7.0, 15.0), _rng.randf_range(0.7, 1.2), 1100.0, 0.9, F_POP)
	for i in 8:
		var a2 := _rng.randf() * TAU
		_emit(p + Vector2(cos(a2), sin(a2)) * 40.0, Vector2(cos(a2), sin(a2)) * _rng.randf_range(80.0, 200.0), K_SMOKE, Color(c.darkened(0.5), 0.5), _rng.randf_range(30.0, 46.0), _rng.randf_range(0.9, 1.3), -50.0, 1.6, F_GROW)
	_confetti_cone(p, 44, 900.0, -PI * 0.5, 1.4)
	for j in 3:
		var off := Vector2((float(j) - 1.0) * 170.0, -140.0 - 50.0 * float(j % 2))
		_queue(0.15 + 0.14 * float(j), _firework_burst.bind(p + off, FESTIVE[(j * 2 + 1) % FESTIVE.size()], 1.2))


## Coins fly from `from` to `to` (e.g. a HUD counter; UI space is fine): they burst out, curve and home in,
## spinning, each landing with a tiny sparkle pop and a coin_arrived(to) signal. Staggered; capped.
func coin_fly(from: Vector2, to: Vector2, n: int = 8) -> void:
	var cnt := clampi(n, 1, 24)
	var d := to - from
	var side := Vector2(-d.y, d.x).normalized() if d.length_squared() > 1.0 else Vector2.RIGHT
	for i in cnt:
		if _cn >= MAX_COINS:
			return
		var k := _cn
		_cn += 1
		var a := _rng.randf() * TAU
		var spread := Vector2(cos(a), sin(a)) * _rng.randf_range(50.0, 110.0)
		_cn_p0[k] = from
		_cn_p1[k] = from + spread + side * _rng.randf_range(-90.0, 90.0) - d * 0.12
		_cn_p2[k] = to
		_cn_t[k] = 0.0
		_cn_dur[k] = _rng.randf_range(0.55, 0.8)
		_cn_delay[k] = 0.045 * float(i)
		_cn_spin[k] = _rng.randf() * TAU
	_dirty = true


## Live coins of coin_fly (tests / UI).
func coin_count() -> int:
	return _cn


## Radial soft light rays (additive pass only): n rays of length len that grow and fade.
func _rays(p: Vector2, c: Color, n: int, len: float, life: float, rot0: float) -> void:
	for i in n:
		var a := rot0 + TAU * float(i) / float(n) + _rng.randf_range(-0.08, 0.08)
		_emit(p, Vector2.ZERO, K_RAY, Color(c, 0.55), len * _rng.randf_range(0.7, 1.0), life * _rng.randf_range(0.8, 1.0), 0.0, 0.0, F_GLOW_ONLY | F_GROW)
		if _last_slot >= 0:
			_rot[_last_slot] = a
			_spin[_last_slot] = 0.25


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
	_sh_ttl.fill(0.0)
	_sh_al.fill(0.0)
	_mg_ttl.fill(0.0)
	_mg_al.fill(0.0)
	_gh_ttl.fill(0.0)
	_gh_al.fill(0.0)
	_gh_fill.fill(0)
	_slots_a = 0.0
	_cn = 0
	queue_redraw()
	_glow.queue_redraw()
	_text.queue_redraw()


## Number of live particles (<= MAX_PARTICLES).
func particle_count() -> int:
	return _alive


func is_idle() -> bool:
	return _alive == 0 and _rings.is_empty() and _splats.is_empty() and _texts.is_empty() and _pending.is_empty() \
		and _aura_a <= 0.0 and _slots_a <= 0.0 and _cn == 0


# =============================================================================================== effects

func _fx_pop(pos: Vector2, c: Color, m: float) -> void:
	_add_ring(pos, c.lightened(0.35), 12.0, 62.0 * m, 7.0, 0.32, 0.03)
	var n := int(9 * m)
	var base := _rng.randf() * TAU
	for i in n:
		var a := base + TAU * float(i) / float(n) + _rng.randf_range(-0.15, 0.15)
		_emit(pos, Vector2(cos(a), sin(a)) * _rng.randf_range(260.0, 400.0) * m, K_CIRCLE, c.lightened(_rng.randf_range(0.05, 0.35)), _rng.randf_range(6.0, 9.5) * sqrt(m), _rng.randf_range(0.38, 0.55), 260.0, 4.5, F_POP)
	for i in 4:
		var a2 := base + TAU * (float(i) + 0.5) / 4.0
		_emit(pos + Vector2(cos(a2), sin(a2)) * 14.0, Vector2(cos(a2), sin(a2)) * _rng.randf_range(90.0, 150.0), K_SPARKLE, Color.WHITE, _rng.randf_range(8.0, 11.0), 0.42, 0.0, 3.0, F_GLOW | F_POP)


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
	_last_slot = -1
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
	_last_slot = i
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
	_update_slots(delta)
	if _cn > 0:
		_update_coins(delta)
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
	var busy := _alive > 0 or not _rings.is_empty() or not _splats.is_empty() or _aura_a > 0.0 or _slots_a > 0.0 or _cn > 0
	if busy or _dirty:
		queue_redraw()
		_glow.queue_redraw()
	if not _texts.is_empty() or _dirty:
		_text.queue_redraw()
	_dirty = busy or not _texts.is_empty()


func _update_slots(delta: float) -> void:
	_sh_calls = 0
	_mg_calls = 0
	_gh_calls = 0
	if _slots_a <= 0.0 and _sh_ttl[0] <= 0.0 and _sh_ttl[1] <= 0.0 and _sh_ttl[2] <= 0.0 \
			and _mg_ttl[0] <= 0.0 and _mg_ttl[1] <= 0.0 and _mg_ttl[2] <= 0.0 \
			and _gh_ttl[0] <= 0.0 and _gh_ttl[1] <= 0.0 and _gh_ttl[2] <= 0.0:
		return
	var amax := 0.0
	for k in MAX_SLOTS:
		var a := _sh_al[k]
		if _sh_ttl[k] > 0.0:
			_sh_ttl[k] -= delta
			a = minf(a + delta * 6.0, 1.0)
		elif a > 0.0:
			a = maxf(a - delta * 5.0, 0.0)
		_sh_al[k] = a
		var m := _mg_al[k]
		if _mg_ttl[k] > 0.0:
			_mg_ttl[k] -= delta
			m = minf(m + delta * 5.0, 1.0)
		elif m > 0.0:
			m = maxf(m - delta * 5.0, 0.0)
		_mg_al[k] = m
		var g := _gh_al[k]
		if _gh_ttl[k] > 0.0:
			_gh_ttl[k] -= delta
			g = minf(g + delta * 6.0, 1.0)
		elif g > 0.0:
			g = maxf(g - delta * 4.0, 0.0)
		_gh_al[k] = g
		if g > 0.0:
			# sample the trail; after the calls stop the echoes collapse onto the last position
			_gh_acc[k] += delta
			if _gh_acc[k] >= 0.035:
				_gh_acc[k] = 0.0
				var h := (_gh_head[k] + 1) % GHOST_N
				_gh_head[k] = h
				_gh_hist[k * GHOST_N + h] = _gh_pos[k]
				_gh_fill[k] = mini(_gh_fill[k] + 1, GHOST_N)
		amax = maxf(amax, maxf(a, maxf(m, g)))
	_slots_a = amax
	_dirty = true


func _update_coins(delta: float) -> void:
	var i := 0
	while i < _cn:
		if _cn_delay[i] > 0.0:
			_cn_delay[i] -= delta
			i += 1
			continue
		var t := _cn_t[i] + delta / _cn_dur[i]
		_cn_spin[i] += delta * 13.0
		if t >= 1.0:
			_coin_land(_cn_p2[i])
			var last := _cn - 1
			_cn_p0[i] = _cn_p0[last]
			_cn_p1[i] = _cn_p1[last]
			_cn_p2[i] = _cn_p2[last]
			_cn_t[i] = _cn_t[last]
			_cn_dur[i] = _cn_dur[last]
			_cn_delay[i] = _cn_delay[last]
			_cn_spin[i] = _cn_spin[last]
			_cn = last
			continue
		_cn_t[i] = t
		i += 1
	_dirty = true


func _coin_pos(i: int) -> Vector2:
	var t := _cn_t[i]
	var e := 0.5 * (t + t * t * t)
	var u := 1.0 - e
	return _cn_p0[i] * (u * u) + _cn_p1[i] * (2.0 * u * e) + _cn_p2[i] * (e * e)


func _coin_land(p: Vector2) -> void:
	_add_ring(p, Color(GOLD_LIGHT, 0.9), 4.0, 26.0, 3.0, 0.2, 0.0)
	_emit(p, Vector2.ZERO, K_FLARE, Color(1, 0.95, 0.7, 0.9), 26.0, 0.18, 0.0, 0.0, F_GLOW_ONLY | F_KEEP)
	for j in 2:
		var a := _rng.randf() * TAU
		_emit(p, Vector2(cos(a), sin(a)) * _rng.randf_range(60.0, 130.0), K_SPARKLE, GOLD_LIGHT, _rng.randf_range(5.0, 7.0), 0.3, 0.0, 3.0, F_GLOW)
	coin_arrived.emit(p)


# =============================================================================================== draw

func _scale_of(i: int) -> float:
	var k := 1.0 - _life[i] / _max[i]
	if _flags[i] & F_GROW:
		return 0.35 + 0.65 * (1.0 - pow(1.0 - k, 2.0))
	var s := 1.0 - smoothstep(0.55, 1.0, k)
	if _flags[i] & F_POP:
		# ease-out-back pop-in with a little overshoot
		s *= 0.25 + 0.75 * U.ease_out_back(k / 0.16, 2.6)
	return maxf(s, 0.0)


func _alpha_of(i: int) -> float:
	var k := 1.0 - _life[i] / _max[i]
	var a := 1.0 - smoothstep(0.6, 1.0, k)
	if _flags[i] & F_GROW:
		a = smoothstep(0.0, 0.08, k) * (1.0 - k) * (1.0 - k)
	elif _flags[i] & F_GLOW_ONLY:
		a = 1.0 - smoothstep(0.25, 1.0, k)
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
			if _flags[i] & F_GLOW_ONLY:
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
				K_SMOKE:
					U.spr_xf(self, tex, B.SMOKE, p, _rot[i] * 0.3, r, r, c)
				K_COIN:
					U.spr_xf(self, tex, B.COIN, p, 0.0, r * maxf(absf(cos(_rot[i] * 2.0)), 0.15), r, c)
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
	if _slots_a > 0.0:
		_draw_slots(tex)
	if _cn > 0:
		for i in _cn:
			if _cn_delay[i] > 0.0:
				continue
			var t := _cn_t[i]
			var pop := 0.3 + 0.7 * U.ease_out_back(t / 0.18, 2.4)
			var r := 15.0 * pop * (1.0 - 0.25 * smoothstep(0.75, 1.0, t))
			var fl := cos(_cn_spin[i])
			var col := GOLD.lerp(Color("ffb02e"), 0.35 * (1.0 - absf(fl)))
			U.spr_xf(self, tex, B.COIN, _coin_pos(i), 0.0, r * maxf(absf(fl), 0.14), r, col)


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
			var fl := _flags[i]
			if fl & F_GLOW_ONLY:
				_draw_glow_only(tex, i)
				continue
			if not (fl & F_GLOW):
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
	if _slots_a > 0.0:
		_draw_slots_glow(tex)
	if _cn > 0:
		for i in _cn:
			if _cn_delay[i] <= 0.0:
				U.spr(_glow, tex, B.GLOW, _coin_pos(i), 30.0, Color(1.0, 0.82, 0.3, 0.38))


func _draw_glow_only(tex: Texture2D, i: int) -> void:
	var a := _alpha_of(i)
	var c := _col[i]
	c.a *= a
	if c.a <= 0.004:
		return
	var r := _size[i] * _scale_of(i)
	var p := _pos[i]
	match _kind[i]:
		K_FLARE:
			var k := 1.0 - _life[i] / _max[i]
			var fr := _size[i] * (0.55 + 0.45 * U.ease_out_back(k / 0.2, 2.0)) * (1.0 - 0.3 * k)
			U.spr_xf(_glow, tex, B.FLARE, p, _rot[i] * 0.08, fr, fr, c)
		K_RAY:
			var d := Vector2(cos(_rot[i]), sin(_rot[i]))
			U.spr_xf(_glow, tex, B.RAY, p + d * r * 0.5, _rot[i], r * 0.5, r * 0.13, c)
		_:
			U.spr(_glow, tex, B.GLOW, p, r * 1.6, c)


## Shield bubbles, magnet fields and ghost echoes (normal-blend part).
func _draw_slots(tex: Texture2D) -> void:
	for k in MAX_SLOTS:
		var g := _gh_al[k]
		if g > 0.0 and _gh_fill[k] > 1:
			var col := _gh_col[k].lightened(0.25)
			var rad := _gh_rad[k]
			var n := _gh_fill[k]
			for e in range(n - 1, 0, -1):
				var idx := k * GHOST_N + posmod(_gh_head[k] - e, GHOST_N)
				var f := float(e) / float(GHOST_N)
				var rr := rad * (1.0 - 0.07 * float(e))
				U.spr(self, tex, B.SOFT, _gh_hist[idx], rr * 1.25, Color(col, g * 0.3 * (1.0 - f)))
				U.spr(self, tex, B.DISC, _gh_hist[idx], rr * 0.92, Color(col, g * 0.26 * (1.0 - f)))
	for k in MAX_SLOTS:
		var a := _sh_al[k]
		if a <= 0.0:
			continue
		var st := _sh_str[k]
		var flick := 1.0 if st > 0.34 else 0.62 + 0.38 * sin(_t * 38.0)
		var r := _sh_r[k]
		var wob := sin(_t * 5.3 + float(k) * 1.7) * 0.035
		U.spr_xf(self, tex, B.SHIELD, _sh_pos[k], sin(_t * 0.7) * 0.3, r * (1.0 + wob), r * (1.0 - wob), Color(SHIELD_COL, a * (0.5 + 0.4 * st) * flick))
	var qn := 8 if Tuning.quality > 0 else 4
	for k in MAX_SLOTS:
		var m := _mg_al[k]
		if m <= 0.0:
			continue
		var r := _mg_r[k]
		var p := _mg_pos[k]
		for i in 3:
			var f := fposmod(_t * 0.85 + float(i) / 3.0, 1.0)
			var al := m * smoothstep(0.0, 0.3, f) * (1.0 - smoothstep(0.8, 1.0, f)) * 0.55
			U.ring_spr(self, tex, p, r * (1.0 - 0.8 * f), 2.5 + 2.0 * f, Color(MAGNET_A if i % 2 == 0 else MAGNET_B, al))
		for j in qn:
			var ang := TAU * float(j) / float(qn) + _t * 0.35
			var f2 := fposmod(_t * 1.25 + float(j) * 0.37, 1.0)
			var d := Vector2(cos(ang), sin(ang))
			var al2 := m * sin(f2 * PI) * 0.75
			U.spr_xf(self, tex, B.STREAK, p + d * r * (1.05 - 0.8 * f2), ang, 13.0, 3.5, Color(MAGNET_B if j % 2 == 0 else MAGNET_A, al2))


## Shield / magnet / ghost glow (additive part).
func _draw_slots_glow(tex: Texture2D) -> void:
	for k in MAX_SLOTS:
		var a := _sh_al[k]
		if a > 0.0:
			var st := _sh_str[k]
			var r := _sh_r[k]
			var p := _sh_pos[k]
			U.soft_ring(_glow, tex, p, r * 0.96, Color(SHIELD_COL, a * (0.25 + 0.25 * st)))
			for j in 2:
				var ang := _t * 2.1 + PI * float(j) + float(k)
				U.spr_xf(_glow, tex, B.FLARE, p + Vector2(cos(ang), sin(ang)) * r * 0.86, 0.0, 16.0 - 5.0 * float(j), 16.0 - 5.0 * float(j), Color(1, 1, 1, a * (0.8 - 0.35 * float(j)) * (0.5 + 0.5 * st)))
		var m := _mg_al[k]
		if m > 0.0:
			U.soft_ring(_glow, tex, _mg_pos[k], _mg_r[k], Color(MAGNET_A.lerp(MAGNET_B, 0.5 + 0.5 * sin(_t * 3.0)), m * 0.16))
		var g := _gh_al[k]
		if g > 0.0 and _gh_fill[k] > 2:
			var col := _gh_col[k].lightened(0.45)
			for e in [2, 4]:
				if e >= _gh_fill[k]:
					continue
				var idx: int = k * GHOST_N + posmod(_gh_head[k] - e, GHOST_N)
				var tw := 0.5 + 0.5 * sin(_t * 17.0 + float(e) * 2.0)
				U.spr_xf(_glow, tex, B.SPARKLE, _gh_hist[idx] + Vector2(_gh_rad[k] * 0.4, -_gh_rad[k] * 0.3), 0.0, 9.0, 9.0, Color(col, g * 0.6 * tw))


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
		# slow golden light rays turning behind the blob
		for j in 5:
			var ra := _t * 0.6 + TAU * float(j) / 5.0 + float(k)
			var d := Vector2(cos(ra), sin(ra))
			var rl := r * (1.55 + 0.25 * sin(_t * 2.0 + float(j) * 1.3))
			U.spr_xf(_glow, tex, B.RAY, p + d * rl * 0.5, ra, rl * 0.5, rl * 0.16, Color(1.0, 0.86, 0.45, 0.2 * a))
		for i in n:
			var ang := _t * 2.6 + TAU * float(i) / float(n) + float(k) * 0.5
			var rr := r * (1.25 + 0.12 * sin(_t * 4.0 + float(i)))
			var c := Color.from_hsv(fposmod(_t * 0.35 + float(i) / float(n), 1.0), 0.55, 1.0, 0.85 * a)
			U.spr_xf(_glow, tex, B.SPARKLE, p + Vector2(cos(ang), sin(ang)) * rr, ang, 9.0, 9.0, c)
