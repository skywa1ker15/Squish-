extends SceneTree
## Raw background shader contact pass: renders each mode to /tmp scratch.
const OUT := "/tmp/claude-0/s/876931534889/scratchpad/fx/"

func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var ids: Array = ThemeStyles.IDS if args.is_empty() else args
	var cr := ColorRect.new()
	cr.size = Vector2(720, 1280)
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/shaders/background.gdshader")
	cr.material = m
	get_root().add_child(cr)
	for id in ids:
		var st: Dictionary = ThemeStyles.get_style(id)
		m.set_shader_parameter("mode", st.bg_mode)
		m.set_shader_parameter("c_top", st.bg_top)
		m.set_shader_parameter("c_bottom", st.bg_bottom)
		m.set_shader_parameter("c_accent", st.bg_accent)
		m.set_shader_parameter("c_accent2", st.bg_accent2)
		m.set_shader_parameter("size", Vector2(720, 1280))
		m.set_shader_parameter("scroll", 300.0)
		for i in 6:
			await process_frame
		get_root().get_texture().get_image().save_png(OUT + "raw_" + id + ".png")
	quit(0)
