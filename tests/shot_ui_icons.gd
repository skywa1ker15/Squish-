extends SceneTree
## Screenshot: every UiIcon on light & coloured buttons + button styles.

func _initialize() -> void:
	await process_frame
	root.theme = UiKit.theme()
	var bg := ColorRect.new()
	bg.color = Color("ffd1e6")
	bg.size = Vector2(720, 1280)
	root.add_child(bg)
	var grid := GridContainer.new()
	grid.columns = 6
	grid.position = Vector2(20, 20)
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 18)
	root.add_child(grid)
	var i := 0
	for n in UiIcon.ICONS:
		var ic := UiIcon.make(n, 96, UiKit.C_PINK if i % 3 == 0 else (UiKit.C_TEXT if i % 3 == 1 else Color.WHITE))
		ic.shadow = i % 3 == 2
		grid.add_child(ic)
		i += 1
	var vb := VBoxContainer.new()
	vb.position = Vector2(30, 760)
	vb.add_theme_constant_override("separation", 20)
	root.add_child(vb)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	vb.add_child(hb)
	for st in ["primary", "secondary", "accent", "gold"]:
		hb.add_child(UiKit.button(st.to_upper(), st, 30, Vector2(150, 90)))
	var hb2 := HBoxContainer.new()
	hb2.add_theme_constant_override("separation", 16)
	vb.add_child(hb2)
	hb2.add_child(UiKit.icon_text_button("play", "PLAY", "primary", 56, Vector2(380, 140)))
	hb2.add_child(UiKit.icon_button("settings", "secondary", 110))
	hb2.add_child(UiKit.icon_button("pause", "sky", 110))
	var hb3 := HBoxContainer.new()
	hb3.add_theme_constant_override("separation", 16)
	vb.add_child(hb3)
	var dis := UiKit.button("LOCKED", "primary", 34, Vector2(220, 96))
	dis.disabled = true
	hb3.add_child(dis)
	hb3.add_child(UiKit.button("DANGER", "danger", 34, Vector2(200, 96)))
	hb3.add_child(UiKit.coin_pill())
	vb.add_child(UiKit.title_label("COLLECTION", 56))
	for f in 20:
		await process_frame
	root.get_texture().get_image().save_png("/tmp/claude-0/s/876931534889/scratchpad/icons.png")
	quit(0)
