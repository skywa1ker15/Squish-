extends Camera2D
## Screen-shake camera using a trauma model: shake = trauma^2 * smooth noise (offset + a little roll),
## plus a short zoom "punch" for big moments. Centred on the view so roll/zoom pivot around the middle.
## Respects Save setting "screen_shake".

const MAX_OFFSET := Vector2(26.0, 22.0)
const MAX_ROLL := 0.028
const DECAY := 1.7              ## trauma per second

var trauma := 0.0
var shake_enabled := true
var _noise := FastNoiseLite.new()
var _t := 0.0
var _punch := 0.0               ## current zoom punch amount (0..~0.06)
var _punch_v := 0.0
var _kick := Vector2.ZERO       ## directional nudge offset (dash kick / near-miss nudge), spring back to 0
var _kick_v := Vector2.ZERO


func _init() -> void:
	anchor_mode = Camera2D.ANCHOR_MODE_DRAG_CENTER
	ignore_rotation = false
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.9
	_noise.seed = 7


func _ready() -> void:
	shake_enabled = bool(Save.get_setting("screen_shake", true))
	if not Save.settings_changed.is_connected(_on_setting):
		Save.settings_changed.connect(_on_setting)
	fit(get_viewport().get_visible_rect().size)
	make_current()


func fit(view: Vector2) -> void:
	position = view * 0.5


func _on_setting(key: String, value: Variant) -> void:
	if key == "screen_shake":
		shake_enabled = bool(value)


## Add trauma (0..1). Strong hits ~0.6, impacts ~0.1-0.3.
func add_trauma(amount: float) -> void:
	trauma = clampf(trauma + amount, 0.0, 1.0)


## Short zoom-in pulse (amount ~0.02..0.06).
func punch(amount: float = 0.035) -> void:
	if not shake_enabled:
		return
	_punch_v += amount * 26.0


## Directional nudge: the view lurches along dir (px of initial velocity ~ amount * 40) and springs back.
func kick(dir: Vector2, amount: float = 1.0) -> void:
	if not shake_enabled or dir == Vector2.ZERO:
		return
	_kick_v += dir.normalized() * amount * 260.0


## Real (unscaled) delta drives the shake so slow-motion still feels punchy.
func update_shake(real_dt: float) -> void:
	_t += real_dt
	trauma = maxf(0.0, trauma - DECAY * real_dt)
	# critically-damped-ish spring for the zoom punch
	_punch_v += (-_punch * 320.0 - _punch_v * 22.0) * real_dt
	_punch += _punch_v * real_dt
	_kick_v += (-_kick * 260.0 - _kick_v * 20.0) * real_dt
	_kick += _kick_v * real_dt
	if not shake_enabled:
		offset = Vector2.ZERO
		rotation = 0.0
		zoom = Vector2.ONE
		return
	var s := trauma * trauma
	if s <= 0.0001 and _kick.length_squared() < 0.01 and absf(_punch) < 0.0005 and absf(_punch_v) < 0.001:
		if offset != Vector2.ZERO or rotation != 0.0 or zoom != Vector2.ONE:
			offset = Vector2.ZERO
			rotation = 0.0
			zoom = Vector2.ONE
		return
	offset = Vector2(MAX_OFFSET.x * s * _noise.get_noise_2d(_t * 60.0, 0.0),
		MAX_OFFSET.y * s * _noise.get_noise_2d(0.0, _t * 60.0 + 100.0)) - _kick
	rotation = MAX_ROLL * s * _noise.get_noise_2d(_t * 45.0 + 300.0, 50.0)
	var z := 1.0 + maxf(_punch, -0.02) + s * 0.012
	zoom = Vector2(z, z)


func reset_shake() -> void:
	trauma = 0.0
	_punch = 0.0
	_punch_v = 0.0
	_kick = Vector2.ZERO
	_kick_v = Vector2.ZERO
	offset = Vector2.ZERO
	rotation = 0.0
	zoom = Vector2.ONE
