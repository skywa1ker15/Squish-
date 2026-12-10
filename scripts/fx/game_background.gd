class_name GameBackground
extends CanvasLayer
## layer = -10. Full-screen animated theme background + ambient particles + near parallax / creature layer.
##
## Performance: the theme shader (background.gdshader) renders into a LOW-RES SubViewport (Tuning.quality:
## 2 -> 1/2, 1 -> 0.4, 0 -> 1/3 of the design resolution, i.e. ~25 % or less of the pixels) and is upscaled
## by ONE cheap opaque composite pass (bg_composite.gdshader) that also does the static vignette, beat pulse,
## fever energy and the theme cross-wipe. Ambient + foreground sprites stay crisp at full resolution and
## batch into ~2 draw calls each (shared FX atlas).
## Theme changes (set_theme(id) without `instant`) play a 1 s wipe: the new zone flows in from the top behind
## a glowing seam while the old ambient life fades out.
## Environments: every theme has a far-layer landmark (castle, ship & reef, temple, skyline, volcano, gas giant,
## crystal spires, lighthouse cliff, bubble towers, mountains) and 4 variants (set_variant: 0 dawn, 1 day,
## 2 dusk, 3 night: palette, sky body, landmark tint / rim light, stars, night lights) that cross-fade over
## VARIANT_TIME by lerping shader uniforms (no extra pass). set_weather(id) adds one batched, quality-scaled
## weather layer (rain, snow, embers, bubbles, leaves, fireflies, fog, stardust) with gusting wind.

const SHADER := preload("res://assets/shaders/background.gdshader")
const COMPOSITE := preload("res://assets/shaders/bg_composite.gdshader")
const U := preload("res://scripts/fx/fx_util.gd")
const Ambient := preload("res://scripts/fx/ambient_particles.gd")
const Foreground := preload("res://scripts/fx/foreground_layer.gd")
const Weather := preload("res://scripts/fx/weather_layer.gd")
const FADE_TIME := 1.0
const VARIANT_TIME := 2.5
const WEATHER_IDS := ["", "rain", "snow", "embers", "bubbles", "leaves", "fireflies", "fog", "stardust"]
const RES_SCALE := [0.34, 0.4, 0.5]     ## background render scale per Tuning.quality

var theme_id := ""

var _view := Vector2(720, 1280)
var _cur: Control = null        # holder: ambient + foreground of the current theme
var _old: Control = null
var _fade := 1.0
var _scroll := 0.0
var _speed := 0.0
var _pulse := 0.0
var _fever_on := false
var _fever := 0.0
var _quality := -1
var _scale := 0.5

var _sv: Array = []             # 2 SubViewports (current / previous theme)
var _sv_mat: Array = []         # their background ShaderMaterials
var _sv_theme: Array = ["", ""]
var _ci := 0                    # index of the current theme's SubViewport
var _comp: ColorRect
var _cmat: ShaderMaterial

var _variant := -1               # requested variant (-1: each theme's default)
var _vp: Dictionary = {}         # variant params currently shown
var _vp_from: Dictionary = {}
var _vp_to: Dictionary = {}
var _vt := 1.0                   # variant transition progress (>= 1: idle)
var _weather: Node2D
var _fog := 0.0                  # shown fog amount (fades with the weather layer)


func _init() -> void:
	layer = -10
	for i in 2:
		var sv := SubViewport.new()
		sv.name = "BgRender%d" % i
		sv.disable_3d = true
		sv.transparent_bg = false
		sv.gui_disable_input = true
		sv.render_target_update_mode = SubViewport.UPDATE_DISABLED
		var rect := ColorRect.new()
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.color = Color.WHITE
		var mat := ShaderMaterial.new()
		mat.shader = SHADER
		rect.material = mat
		sv.add_child(rect)
		add_child(sv)
		_sv.append(sv)
		_sv_mat.append(mat)
	_comp = ColorRect.new()
	_comp.name = "Composite"
	_comp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cmat = ShaderMaterial.new()
	_cmat.shader = COMPOSITE
	_comp.material = _cmat
	add_child(_comp)
	_weather = Weather.new()
	_weather.name = "Weather"
	_weather.z_index = 1
	add_child(_weather)
	visibility_changed.connect(_update_render_modes)


func _ready() -> void:
	U.ensure_atlas(self)
	get_viewport().size_changed.connect(_on_resize)
	_on_resize()
	if theme_id == "":
		set_theme("candy", true)


func _on_resize() -> void:
	if not is_inside_tree():
		return
	_view = get_viewport().get_visible_rect().size
	_apply_quality(true)
	for h in [_cur, _old]:
		if h != null:
			_fit(h)
	_weather.set_area(Rect2(Vector2.ZERO, _view))


func set_theme(p_theme_id: String, instant: bool = false) -> void:
	var id := p_theme_id if ThemeStyles.IDS.has(p_theme_id) else "candy"
	if is_inside_tree():
		_view = get_viewport().get_visible_rect().size
	if id == theme_id and _cur != null:
		return
	theme_id = id
	if _quality < 0:
		_apply_quality(true)
	var st: Dictionary = ThemeStyles.get_style(id)
	if _old != null:
		_old.queue_free()
		_old = null
	var h := _make_holder(id, st)
	add_child(h)
	var ni := _ci if (_cur == null or instant) else 1 - _ci
	# the new theme starts directly in the requested variant (a running variant blend is finished)
	_vp = ThemeStyles.variant_params(id, _variant)
	_vt = 1.0
	_setup_sv(ni, id, st)
	_cmat.set_shader_parameter("vig_color", st.get("vignette", Color(0.35, 0.08, 0.3)))
	_cmat.set_shader_parameter("vig_strength", 0.34 if bool(st.get("dark", false)) else 0.22)
	if _cur == null or instant:
		if _cur != null:
			_cur.queue_free()
		_cur = h
		_ci = ni
		_fade = 1.0
		h.modulate.a = 1.0
	else:
		_old = _cur
		_cur = h
		_ci = ni
		_fade = 0.0
		h.modulate.a = 0.0
		var acc: Color = st.get("bg_accent", Color.WHITE)
		_cmat.set_shader_parameter("seam_color", acc.lerp(Color.WHITE, 0.45))
	_cmat.set_shader_parameter("tex_a", (_sv[_ci] as SubViewport).get_texture())
	_cmat.set_shader_parameter("tex_b", (_sv[1 - _ci] as SubViewport).get_texture())
	_cmat.set_shader_parameter("mix_t", _fade)
	h.modulate = Color(_vp.tint, h.modulate.a)
	_weather.set_theme_colors(st)
	_update_render_modes()


## Environment variant 0..3 (dawn / day / dusk / night; < 0 = the theme's default). Cross-fades smoothly over
## VARIANT_TIME (instant = true: switch now). Kept across theme changes.
func set_variant(v: int, instant: bool = false) -> void:
	var nv := clampi(v, -1, ThemeStyles.VARIANT_COUNT - 1)
	var eff_old := get_variant()
	_variant = nv
	if theme_id == "":
		return
	var target := ThemeStyles.variant_params(theme_id, nv)
	if get_variant() == eff_old and _vt >= 1.0 and not instant:
		return
	if instant:
		_vp = target
		_vt = 1.0
		_apply_variant()
		return
	_vp_from = _vp.duplicate()
	_vp_to = target
	_vt = 0.0


## The variant shown (resolved: the theme default when none was requested).
func get_variant() -> int:
	return _variant if _variant >= 0 else ThemeStyles.default_variant(theme_id if theme_id != "" else "candy")


func variant_count() -> int:
	return ThemeStyles.VARIANT_COUNT


func variant_name(v: int = -1) -> String:
	return String(ThemeStyles.VARIANT_NAMES[clampi(get_variant() if v < 0 else v, 0, 3)])


## True while a variant cross-fade is running.
func is_variant_transitioning() -> bool:
	return _vt < 1.0


## Weather: "" (clear), rain, snow, embers, bubbles, leaves, fireflies, fog, stardust. The old weather fades
## out, the new one fades in. Unknown ids clear the weather.
func set_weather(id: String) -> void:
	_weather.set_weather(id if WEATHER_IDS.has(id) else "")


func get_weather() -> String:
	return _weather.target_kind()


func weather_ids() -> Array:
	return WEATHER_IDS.duplicate()


## Current wind (-1..1): gusts drive rain slant, snow / leaf drift and fog flow.
func get_wind() -> float:
	return _weather.wind


## Scroll distance in px (parallax) and speed 0..1 (ambient intensity/streaks).
func set_scroll(px: float, speed01: float = 0.0) -> void:
	var d := px - _scroll
	_scroll = px
	_speed = clampf(speed01, 0.0, 1.0)
	for i in 2:
		var m: ShaderMaterial = _sv_mat[i]
		m.set_shader_parameter("scroll", px * _scale)
		m.set_shader_parameter("speed", _speed)
	for h in [_cur, _old]:
		if h == null:
			continue
		var amb: Node2D = h.get_meta("amb")
		amb.apply_scroll(d)
		amb.speed01 = _speed
		var fg: Node2D = h.get_meta("fg")
		fg.apply_scroll(d)
	_weather.apply_scroll(d)
	_weather.speed01 = _speed


## Beat pulse: subtle brightness + scale breathing of the whole world backdrop (strength 0..1, decays fast).
func pulse(strength: float) -> void:
	_pulse = maxf(_pulse, clampf(strength, 0.0, 1.0))


## Fever: golden/rainbow energy edges, warm grade and golden speed streaks (fades in/out smoothly).
func set_fever(on: bool) -> void:
	_fever_on = on


func is_fever() -> bool:
	return _fever_on


## True while a theme cross-wipe is playing.
func is_transitioning() -> bool:
	return _old != null


func get_style() -> Dictionary:
	return ThemeStyles.get_style(theme_id if theme_id != "" else "candy")


func _process(delta: float) -> void:
	if Tuning.quality != _quality:
		_apply_quality(false)
	if _old != null:
		_fade = minf(_fade + delta / FADE_TIME, 1.0)
		# ambient life: old fades out quickly, new fades in behind the seam
		_cur.modulate.a = smoothstep(0.15, 0.85, _fade)
		_old.modulate.a = 1.0 - smoothstep(0.0, 0.6, _fade)
		_cmat.set_shader_parameter("mix_t", _fade)
		if _fade >= 1.0:
			_old.queue_free()
			_old = null
			_cmat.set_shader_parameter("mix_t", 1.0)
			_update_render_modes()
	if _pulse > 0.0:
		_pulse = maxf(_pulse - delta * 3.2, 0.0)
		_cmat.set_shader_parameter("pulse", _pulse * _pulse)
	var ft := 1.0 if _fever_on else 0.0
	if _fever != ft:
		_fever = move_toward(_fever, ft, delta * (2.0 if _fever_on else 1.2))
		_cmat.set_shader_parameter("fever", _fever)
	for h in [_cur, _old]:
		if h == null:
			continue
		var amb: Node2D = h.get_meta("amb")
		amb.pulse = _pulse
		amb.fever = _fever
		var fg: Node2D = h.get_meta("fg")
		fg.pulse = _pulse
		fg.fever = _fever
	if _vt < 1.0:
		_vt = minf(_vt + delta / VARIANT_TIME, 1.0)
		var e := _vt * _vt * (3.0 - 2.0 * _vt)
		_vp = U.lerp_variant(_vp_from, _vp_to, e)
		_apply_variant()
	# weather fog lives in the theme shader (low-res pass); it follows the weather layer's fade
	var f: float = _weather.fog_amount()
	if absf(f - _fog) > 0.0005:
		_fog = f
		for i in 2:
			(_sv_mat[i] as ShaderMaterial).set_shader_parameter("fog", _fog)
	if _fog > 0.0:
		for i in 2:
			(_sv_mat[i] as ShaderMaterial).set_shader_parameter("wind", _weather.wind)


## Pushes the current variant params into the current theme render + sprite tint.
func _apply_variant() -> void:
	if _vp.is_empty():
		return
	U.apply_variant_params(_sv_mat[_ci], _vp)
	if _cur != null:
		_cur.modulate = Color(_vp.tint, _cur.modulate.a)
	_weather.tint = _vp.tint


func _apply_quality(force: bool) -> void:
	var q := clampi(Tuning.quality, 0, 2)
	if q == _quality and not force:
		return
	_quality = q
	_scale = float(RES_SCALE[q])
	var sz := Vector2i(maxi(16, int(ceil(_view.x * _scale))), maxi(16, int(ceil(_view.y * _scale))))
	for i in 2:
		var sv: SubViewport = _sv[i]
		sv.size = sz
		var rect: ColorRect = sv.get_child(0)
		rect.position = Vector2.ZERO
		rect.size = Vector2(sz)
		var m: ShaderMaterial = _sv_mat[i]
		m.set_shader_parameter("size", Vector2(sz))
		m.set_shader_parameter("scroll", _scroll * _scale)
		m.set_shader_parameter("lod", q)
	_comp.position = Vector2.ZERO
	_comp.size = _view
	_cmat.set_shader_parameter("size", _view)


func _setup_sv(i: int, id: String, st: Dictionary) -> void:
	var m: ShaderMaterial = _sv_mat[i]
	U.apply_bg_params(m, st, _variant)
	if not _vp.is_empty():
		U.apply_variant_params(m, _vp)
	m.set_shader_parameter("fog", _fog)
	m.set_shader_parameter("scroll", _scroll * _scale)
	m.set_shader_parameter("speed", _speed)
	m.set_shader_parameter("lod", _quality)
	m.set_shader_parameter("time_offset", float(ThemeStyles.IDS.find(id)) * 7.3)
	_sv_theme[i] = id


func _update_render_modes() -> void:
	var on := visible
	for i in 2:
		var sv: SubViewport = _sv[i]
		var active: bool = on and (i == _ci or _old != null) and String(_sv_theme[i]) != ""
		sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED


func _make_holder(id: String, st: Dictionary) -> Control:
	var h := Control.new()
	h.name = "Bg_" + id
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var amb: Node2D = Ambient.new()
	h.add_child(amb)
	amb.configure(String(st.ambient), st.ambient_colors, Rect2(Vector2.ZERO, _view))
	amb.speed01 = _speed
	var fg: Node2D = Foreground.new()
	h.add_child(fg)
	fg.configure(id, Rect2(Vector2.ZERO, _view))
	h.set_meta("amb", amb)
	h.set_meta("fg", fg)
	_fit(h)
	return h


func _fit(h: Control) -> void:
	h.position = Vector2.ZERO
	h.size = _view
	var amb: Node2D = h.get_meta("amb")
	amb.set_area(Rect2(Vector2.ZERO, _view))
	var fg: Node2D = h.get_meta("fg")
	fg.set_area(Rect2(Vector2.ZERO, _view))
