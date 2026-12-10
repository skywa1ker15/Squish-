class_name ScreenOverlay
extends CanvasLayer
## layer = 5. Damage edge pulse, full-screen flash, slow-mo grade + tint, safe-zone edge glow, fever rim,
## zone wipe — ONE Control drawn with one cheap shader (no screen-texture read) that is HIDDEN whenever
## nothing is active (0 draw calls, 0 fill cost). When only edge effects run (fever rim / safe glow /
## damage pulse) it draws just 4 thin edge strips (one batched draw call, ~15-35 % of the pixels) instead
## of a full-screen quad, so a long fever costs almost nothing. The static vignette is drawn by the
## GameBackground composite pass instead.
## Animations run on real (unscaled) time so they look the same during slow-motion and hit-stop.

const VIGNETTE := preload("res://assets/shaders/vignette.gdshader")

const DAMAGE_TIME := 0.65
const WIPE_TIME := 0.85
const SWEEP_TIME := 1.5
const WARN_TIME := 2.4
const WARN_BEAT := 0.6

var _rect: Control         # all effects, single pass (draws a full quad or 4 edge strips)
var _mat: ShaderMaterial

var _flash_col := Color(1, 1, 1, 0)
var _flash_t := 0.0
var _flash_dur := 0.0
var _damage := 0.0
var _slowmo := 0.0
var _slowmo_shown := 0.0
var _safe := 0.0
var _safe_shown := 0.0
var _fever := 0.0
var _fever_shown := 0.0
var _wipe := -1.0
var _wipe_col := Color.WHITE
var _sweep := -1.0
var _warn_t := 0.0         # boss warning time left
var _warn_total := 0.0
var _last_us := 0
var _was_active := true
var _view := Vector2(720, 1280)
var _edge_px := -1.0       # < 0: full-screen quad, else width of the 4 edge strips


func _init() -> void:
	layer = 5
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rect = Control.new()
	_rect.name = "Overlay"
	_rect.draw.connect(_draw_rect)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = VIGNETTE
	_rect.material = _mat
	_rect.visible = false
	add_child(_rect)


func _ready() -> void:
	get_viewport().size_changed.connect(_on_resize)
	_on_resize()
	_last_us = Time.get_ticks_usec()


func _on_resize() -> void:
	var sz := get_viewport().get_visible_rect().size
	_view = sz
	_rect.position = Vector2.ZERO
	_rect.size = sz
	_mat.set_shader_parameter("size", sz)
	_rect.queue_redraw()


func _draw_rect() -> void:
	var w := _view.x
	var h := _view.y
	if _edge_px < 0.0 or _edge_px * 2.0 >= minf(w, h):
		_rect.draw_rect(Rect2(Vector2.ZERO, _view), Color.WHITE)
		return
	var e := _edge_px
	_rect.draw_rect(Rect2(0, 0, w, e), Color.WHITE)
	_rect.draw_rect(Rect2(0, h - e, w, e), Color.WHITE)
	_rect.draw_rect(Rect2(0, e, e, h - 2.0 * e), Color.WHITE)
	_rect.draw_rect(Rect2(w - e, e, e, h - 2.0 * e), Color.WHITE)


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


## Fever rim intensity 0..1 (golden-rainbow frame flowing around the screen). Smoothed.
func set_fever(a: float) -> void:
	_fever = clampf(a, 0.0, 1.0)


## Zone change: a bright band in `color` sweeps down the screen (~0.85 s).
func zone_wipe(color: Color) -> void:
	_wipe_col = color
	_wipe = 0.0
	_mat.set_shader_parameter("wipe_color", color)


## Level complete: golden edge glow + a bright light band sweeping diagonally across the screen (~1.5 s).
func level_complete(color: Color = Color(1.0, 0.92, 0.6)) -> void:
	_sweep = 0.0
	_mat.set_shader_parameter("sweep_color", color)


## Boss incoming: red edge pulses with crawling hazard stripes (4 beats, ~2.4 s). Edge strips only (cheap).
func boss_warning(duration: float = WARN_TIME) -> void:
	_warn_t = maxf(duration, 0.2)
	_warn_total = _warn_t


## Optional: tint with the theme (slow-mo edge colour leans toward the theme's vignette hue).
func set_theme(theme_id: String) -> void:
	var st: Dictionary = ThemeStyles.get_style(theme_id)
	var v: Color = st.get("vignette", Color(0.35, 0.08, 0.3))
	_mat.set_shader_parameter("slowmo_color", Color(0.55, 0.3, 1.0).lerp(v.lightened(0.25), 0.3))


## Instantly clears every transient effect (restart / leaving the game).
func reset() -> void:
	_flash_t = 0.0
	_damage = 0.0
	_slowmo = 0.0
	_slowmo_shown = 0.0
	_safe = 0.0
	_safe_shown = 0.0
	_fever = 0.0
	_fever_shown = 0.0
	_wipe = -1.0
	_sweep = -1.0
	_warn_t = 0.0
	_apply()


func is_active() -> bool:
	return _rect.visible


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var dt := clampf(float(now - _last_us) / 1000000.0, 0.0, 0.1)
	_last_us = now
	if _flash_t > 0.0:
		_flash_t = maxf(_flash_t - dt, 0.0)
	if _damage > 0.0:
		_damage = maxf(_damage - dt / DAMAGE_TIME, 0.0)
	if _wipe >= 0.0:
		_wipe += dt / WIPE_TIME
		if _wipe >= 1.0:
			_wipe = -1.0
	if _sweep >= 0.0:
		_sweep += dt / SWEEP_TIME
		if _sweep >= 1.0:
			_sweep = -1.0
	if _warn_t > 0.0:
		_warn_t = maxf(_warn_t - dt, 0.0)
	_slowmo_shown = move_toward(_slowmo_shown, _slowmo, dt * 4.0)
	_safe_shown = move_toward(_safe_shown, _safe, dt * 3.0)
	_fever_shown = move_toward(_fever_shown, _fever, dt * 2.5)
	_apply()


func _apply() -> void:
	var active := _flash_t > 0.0 or _damage > 0.0 or _slowmo_shown > 0.001 or _safe_shown > 0.001 \
		or _fever_shown > 0.001 or _wipe >= 0.0 or _sweep >= 0.0 or _warn_t > 0.0
	_rect.visible = active
	if not active:
		if _was_active:
			_mat.set_shader_parameter("flash_color", Color(_flash_col, 0.0))
		_was_active = false
		return
	_was_active = true
	# edge-only effects -> 4 strips just wide enough for the widest one (widths in shader units of screen width)
	var edge := -1.0
	if _flash_t <= 0.0 and _slowmo_shown <= 0.001 and _wipe < 0.0 and _sweep < 0.0:
		var ew := 0.0
		if _warn_t > 0.0:
			ew = 0.2
		if _fever_shown > 0.001:
			ew = 0.068
		if _safe_shown > 0.001:
			ew = maxf(ew, 0.13)
		if _damage > 0.0:
			ew = maxf(ew, 0.23)
		edge = ceilf(ew * _view.x) + 2.0
	if edge != _edge_px:
		_edge_px = edge
		_rect.queue_redraw()
	var fa := 0.0
	if _flash_t > 0.0:
		var k := _flash_t / _flash_dur
		fa = _flash_col.a * k * k
	_mat.set_shader_parameter("flash_color", Color(_flash_col, fa))
	# ease-out damage so the first frames hit hard
	_mat.set_shader_parameter("damage", _damage * _damage * (3.0 - 2.0 * _damage))
	_mat.set_shader_parameter("safe", _safe_shown)
	_mat.set_shader_parameter("slowmo", _slowmo_shown)
	_mat.set_shader_parameter("fever", _fever_shown)
	_mat.set_shader_parameter("wipe", _wipe)
	_mat.set_shader_parameter("sweep", _sweep)
	var w := 0.0
	if _warn_t > 0.0:
		# sharp attack, smooth decay per beat; fades in/out over the whole warning
		var el := fmod(_warn_total - _warn_t, WARN_BEAT) / WARN_BEAT
		w = pow(1.0 - el, 2.2) * 0.75 + 0.25
		w *= minf(1.0, _warn_t / 0.3)
	_mat.set_shader_parameter("warn", w)


## Current values (for tests / debugging).
func get_state() -> Dictionary:
	return {"flash": _flash_t, "damage": _damage, "slowmo": _slowmo_shown, "safe": _safe_shown,
		"fever": _fever_shown, "wipe": _wipe, "sweep": _sweep, "warn": _warn_t, "visible": _rect.visible}
