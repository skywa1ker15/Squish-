extends ColorRect
## Full-rect animated backdrop for menu screens, tinted from the equipped (or given) theme's palette.

const SHADER := preload("res://assets/shaders/ui_backdrop.gdshader")

var _mat: ShaderMaterial


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	material = _mat
	color = Color.WHITE


func _ready() -> void:
	resized.connect(_upd_aspect)
	_upd_aspect()


func _upd_aspect() -> void:
	if size.y > 0.0:
		_mat.set_shader_parameter("aspect", size.x / size.y)


## Uses ThemeStyles colours, softened toward pastel so UI cards read well on top.
func set_theme_id(theme_id: String) -> void:
	var st: Dictionary = ThemeStyles.get_style(theme_id)
	var top: Color = st.get("bg_top", Color("ff9ec7"))
	var bot: Color = st.get("bg_bottom", Color("ffd9a8"))
	var acc: Color = st.get("bg_accent", Color.WHITE)
	set_colors(top, bot, acc)


func set_vignette(v: float) -> void:
	_mat.set_shader_parameter("vignette", v)


func set_colors(top: Color, bottom: Color, accent: Color = Color.WHITE) -> void:
	_mat.set_shader_parameter("top_color", top)
	_mat.set_shader_parameter("bottom_color", bottom)
	_mat.set_shader_parameter("accent", accent)
