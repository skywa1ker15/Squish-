extends SceneTree
## Renders launcher icon + splash from the real blob renderer.
## xvfb-run -a godot --path . --rendering-driver opengl3 --resolution 1024x1024 -s res://tools/render_icons.gd

var bg: ColorRect
var blob: Blob

func _initialize() -> void:
	await process_frame
	var vp := SubViewport.new()
	vp.size = Vector2i(1024, 1024)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	bg = ColorRect.new()
	var g := Gradient.new()
	g.set_color(0, Color("ffb3d4"))
	g.set_color(1, Color("ff6fa8"))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill_from = Vector2(0.2, 0.0)
	tex.fill_to = Vector2(0.8, 1.0)
	var tr := TextureRect.new()
	tr.texture = tex
	tr.size = Vector2(1024, 1024)
	vp.add_child(tr)
	blob = Blob.new()
	vp.add_child(blob)
	blob.init_blob(Vector2(512, 540), 300.0, "classic", "classic")
	blob.set_expression("happy", 0.0)
	var cw := CollisionWorld.new()
	cw.bounds = Rect2(0, 0, 1024, 1024)
	for i in 90:
		blob.step(1.0 / 60.0, cw)
		await process_frame
	var img := vp.get_texture().get_image()
	img.save_png("res://assets/icon/icon.png")
	_save_scaled(img, 192, "res://assets/icon/icon_192.png")
	_save_scaled(img, 432, "res://assets/icon/icon_background_432.png")
	tr.visible = false
	await process_frame
	await process_frame
	var fg := vp.get_texture().get_image()
	# shrink blob into adaptive safe zone (66%)
	var small := fg.duplicate()
	small.resize(285, 285, Image.INTERPOLATE_LANCZOS)
	var fg432 := Image.create(432, 432, false, Image.FORMAT_RGBA8)
	fg432.blit_rect(small, Rect2i(0, 0, 285, 285), Vector2i(73, 73))
	fg432.save_png("res://assets/icon/icon_foreground_432.png")
	var sp := fg.duplicate()
	sp.resize(512, 512, Image.INTERPOLATE_LANCZOS)
	sp.save_png("res://assets/icon/splash.png")
	print("ICONS DONE")
	quit()

func _save_scaled(img: Image, s: int, path: String) -> void:
	var c := img.duplicate()
	c.resize(s, s, Image.INTERPOLATE_LANCZOS)
	c.save_png(path)
