extends SceneTree
## Renders the launcher icons + splash from the real blob renderer.
##   xvfb-run -a -s "-screen 0 1024x1024x24" godot --path . --rendering-driver opengl3 --resolution 1024x1024 \
##     -s res://tools/render_icons.gd
## Outputs (assets/icon/):
##   icon.png / icon_192.png        round legacy icon: gradient disc + blob, transparent corners
##   icon_background_432.png        adaptive background: full-bleed gradient only (the launcher masks it)
##   icon_foreground_432.png        adaptive foreground: blob centred inside the 66% safe circle
##   splash.png                     blob only, transparent

const S := 1024
const OUT := "res://assets/icon/"

var blob: Blob


func _initialize() -> void:
	await process_frame
	var vp := SubViewport.new()
	vp.size = Vector2i(S, S)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var g := Gradient.new()
	g.set_color(0, Color("ffc2dc"))
	g.set_color(1, Color("ff5f9e"))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.width = S
	tex.height = S
	tex.fill_from = Vector2(0.15, 0.0)
	tex.fill_to = Vector2(0.85, 1.0)
	var tr := TextureRect.new()
	tr.texture = tex
	tr.size = Vector2(S, S)
	vp.add_child(tr)
	blob = Blob.new()
	vp.add_child(blob)
	blob.init_blob(Vector2(S * 0.5, S * 0.53), 300.0, "classic", "classic")
	blob.set_expression("happy", 0.0)
	blob.idle_life = false
	var cw := CollisionWorld.new()
	cw.bounds = Rect2(0, 0, S, S)
	# background only
	blob.visible = false
	for i in 4:
		await process_frame
	var bg := vp.get_texture().get_image()
	bg.convert(Image.FORMAT_RGBA8)
	# blob only, settled
	tr.visible = false
	blob.visible = true
	for i in 90:
		blob.step(1.0 / 60.0, cw)
		await process_frame
	var fg := vp.get_texture().get_image()
	fg.convert(Image.FORMAT_RGBA8)

	# adaptive background: full-bleed gradient
	_save_scaled(bg, 432, OUT + "icon_background_432.png")
	# adaptive foreground: blob sits inside the 264 px safe circle of the 432 canvas
	var fg432 := Image.create(432, 432, false, Image.FORMAT_RGBA8)
	var small := fg.duplicate() as Image
	small.resize(340, 340, Image.INTERPOLATE_LANCZOS)
	fg432.blit_rect(small, Rect2i(0, 0, 340, 340), Vector2i(46, 44))
	fg432.save_png(OUT + "icon_foreground_432.png")
	# round legacy icon
	var round := _round_icon(bg, fg)
	round.save_png(OUT + "icon.png")
	_save_scaled(round, 192, OUT + "icon_192.png")
	# splash
	_save_scaled(fg, 512, OUT + "splash.png")
	print("ICONS DONE")
	quit()


## Gradient disc with a soft inner rim, blob composited at 122% (cropped to the canvas), everything outside the circle transparent.
func _round_icon(bg: Image, fg: Image) -> Image:
	var out := bg.duplicate() as Image
	var b := fg.duplicate() as Image
	var bs := int(S * 1.22)
	b.resize(bs, bs, Image.INTERPOLATE_LANCZOS)
	out.blend_rect(b, Rect2i((bs - S) / 2, (bs - S) / 2 - 10, S, S), Vector2i.ZERO)
	var c := Vector2(S, S) * 0.5
	var r := S * 0.5 - 2.0
	for y in S:
		for x in S:
			var d := Vector2(x + 0.5, y + 0.5).distance_to(c)
			var px := out.get_pixel(x, y)
			if d > r - 26.0:
				# inner rim: light glossy edge
				var rim := clampf(1.0 - (r - d) / 26.0, 0.0, 1.0)
				px = px.lerp(Color(1, 1, 1, px.a), rim * rim * 0.22)
			px.a *= clampf(r - d + 0.5, 0.0, 1.0)
			out.set_pixel(x, y, px)
	return out


func _save_scaled(img: Image, s: int, path: String) -> void:
	var c := img.duplicate() as Image
	c.resize(s, s, Image.INTERPOLATE_LANCZOS)
	c.save_png(path)
