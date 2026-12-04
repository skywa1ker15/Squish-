class_name ScreenOverlay
extends CanvasLayer
## layer = 5. Vignette, damage edge pulse, full-screen flash, slow-mo grade + tint, safe-zone edge glow.
## Animations run on real (unscaled) time so they look the same during slow-motion and hit-stop.

const VIGNETTE := preload("res://assets/shaders/vignette.gdshader")
const DESAT := preload("res://assets/shaders/desaturate.gdshader")

const DAMAGE_TIME := 0.65

var _grade: ColorRect      # screen-texture desaturation (only visible during slow-mo)
var _rect: ColorRect       # vignette / glows / flash
var _mat: ShaderMaterial
var _gmat: ShaderMaterial

var _flash_col := Color(1, 1, 1, 0)
var _flash_t := 0.0
var _flash_dur := 0.0
var _damage := 0.0
var _slowmo := 0.0
var _slowmo_shown := 0.0
var _safe := 0.0
var _safe_shown := 0.0
var _last_us := 0


func _init() -> void:
	layer = 5
	process_mode = Node.PROCESS_MODE_ALWAYS
	_grade = ColorRect.new()
	_grade.name = "SlowmoGrade"
	_grade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gmat = ShaderMaterial.new()
	_gmat.shader = DESAT
	_grade.material = _gmat
	_grade.visible = false
	add_child(_grade)
	_rect = ColorRect.new()
	_rect.name = "Vignette"
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = VIGNETTE
	_rect.material = _mat
	add_child(_rect)


func _ready() -> void:
	get_viewport().size_changed.connect(_on_resize)
	_on_resize()
	_last_us = Time.get_ticks_usec()


func _on_resize() -> void:
	var sz := get_viewport().get_visible_rect().size
	for r in [_grade, _rect]:
		(r as ColorRect).position = Vector2.ZERO
		(r as ColorRect).size = sz
	_mat.set_shader_parameter("size", sz)


func flash(color: Color, duration: float = 0.25) -> void:
	_flash_col = color
	_flash_dur = maxf(duration, 0.02)
	_flash_t = _flash_dur


func damage_pulse() -> void:
	_damage = 1.0


## 0 = normal, 1 = full slow-motion tint.
func set_slowmo(amount: float) -> void:
	_slowmo = clampf(amount, 0.0, 1.0)


## Edge glow while inside a safe zone (0..1).
func set_safe(amount: float) -> void:
	_safe = clampf(amount, 0.0, 1.0)


## Optional: tint the vignette with the theme's colour (defaults to a soft plum).
func set_theme(theme_id: String) -> void:
	var st: Dictionary = ThemeStyles.get_style(theme_id)
	_mat.set_shader_parameter("vig_color", st.get("vignette", Color(0.35, 0.08, 0.3)))
	_mat.set_shader_parameter("vig_strength", 0.38 if bool(st.get("dark", false)) else 0.26)


## Instantly clears every transient effect (restart / leaving the game).
func reset() -> void:
	_flash_t = 0.0
	_damage = 0.0
	_slowmo = 0.0
	_slowmo_shown = 0.0
	_safe = 0.0
	_safe_shown = 0.0
	_apply()


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var dt := clampf(float(now - _last_us) / 1000000.0, 0.0, 0.1)
	_last_us = now
	if _flash_t > 0.0:
		_flash_t = maxf(_flash_t - dt, 0.0)
	if _damage > 0.0:
		_damage = maxf(_damage - dt / DAMAGE_TIME, 0.0)
	_slowmo_shown = move_toward(_slowmo_shown, _slowmo, dt * 4.0)
	_safe_shown = move_toward(_safe_shown, _safe, dt * 3.0)
	_apply()


func _apply() -> void:
	var fa := 0.0
	if _flash_t > 0.0:
		var k := _flash_t / _flash_dur
		fa = _flash_col.a * k * k
	_mat.set_shader_parameter("flash_color", Color(_flash_col, fa))
	# ease-out damage so the first frames hit hard
	_mat.set_shader_parameter("damage", _damage * _damage * (3.0 - 2.0 * _damage))
	_mat.set_shader_parameter("safe", _safe_shown)
	_mat.set_shader_parameter("slowmo", _slowmo_shown)
	_grade.visible = _slowmo_shown > 0.01
	if _grade.visible:
		_gmat.set_shader_parameter("amount", _slowmo_shown)


## Current values (for tests / debugging).
func get_state() -> Dictionary:
	return {"flash": _flash_t, "damage": _damage, "slowmo": _slowmo_shown, "safe": _safe_shown}
