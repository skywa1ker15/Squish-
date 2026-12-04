extends SceneTree
## Screenshot of the goo-wipe transition mid-cover over the main menu.

func _initialize() -> void:
	await process_frame
	root.theme = UiKit.theme()
	var Router = root.get_node("Router")
	root.get_node("Save").persist = false
	var host := Node.new()
	root.add_child(host)
	Router.set_host(host)
	Router.instant = true
	Router.goto("menu")
	for f in 30:
		await process_frame
	var p := float(OS.get_environment("P")) if OS.get_environment("P") != "" else 0.55
	Router._mat.set_shader_parameter("center", Vector2(0.5, 0.7))
	Router._mat.set_shader_parameter("color", Color("9b6bff"))
	Router._mat.set_shader_parameter("aspect", 720.0 / 1280.0)
	Router._set_progress(p)
	Router._wipe.visible = true
	for f in 5:
		await process_frame
	root.get_texture().get_image().save_png("/tmp/claude-0/s/876931534889/scratchpad/transition.png")
	print("saved")
	quit(0)
