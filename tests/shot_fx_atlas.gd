extends SceneTree
## Dumps the baked FX sprite atlas (on a checker so alpha is visible) to the scratch folder.
const OUT := "/tmp/claude-0/s/876931534889/scratchpad/fx/"
const Baker := preload("res://scripts/fx/atlas_baker.gd")


func _initialize() -> void:
	await process_frame
	DirAccess.make_dir_recursive_absolute(OUT)
	Baker.ensure(self)
	for i in 10:
		await process_frame
	if Baker.texture == null:
		print("FAIL atlas not baked")
		quit(1)
		return
	var bg := ColorRect.new()
	bg.color = Color("3a2a5a")
	bg.size = Vector2(1024, 1280)
	get_root().add_child(bg)
	var tr := TextureRect.new()
	tr.texture = Baker.texture
	tr.position = Vector2(0, 0)
	tr.size = Vector2(1024, 512)
	get_root().add_child(tr)
	var tr2 := TextureRect.new()
	tr2.texture = Baker.texture
	tr2.modulate = Color("ff6fa8")
	tr2.position = Vector2(0, 560)
	tr2.size = Vector2(512, 256)
	tr2.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr2.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	get_root().add_child(tr2)
	for i in 3:
		await process_frame
	get_root().get_texture().get_image().save_png(OUT + "atlas.png")
	print("atlas ok")
	quit(0)
