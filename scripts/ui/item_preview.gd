extends RefCounted
## Builds the live preview control for any cosmetic (shared by Collection, Themes, Notify unlock cards, Daily).


static func make(kind: String, id: String, size: Vector2, interactive: bool = false) -> Control:
	var c: Control
	match kind:
		"skin", "eyes", "trail", "hat":
			var bp := BlobPreview.new()
			bp.interactive = interactive
			bp.can_sleep = interactive
			var skin := id if kind == "skin" else Save.equipped("skin")
			var eyes := id if kind == "eyes" else Save.equipped("eyes")
			# hats: the preview shows the hat being previewed; other kinds show the worn hat
			bp.hat_id = id if kind == "hat" else Save.equipped("hat")
			if bp.hat_id != "none" and kind != "trail":
				bp.headroom = 0.22
			if kind == "trail":
				bp.blob_scale = 1.15
				bp.configure(skin, eyes, id, "orbit")
			else:
				bp.configure(skin, eyes, "", "idle")
			c = bp
		"effect":
			var ep := EffectPreview.new()
			ep.set_effect_id(id)
			c = ep
		"theme":
			var tp := ThemePreview.new()
			tp.set_theme_id(id)
			c = tp
		_:
			c = Control.new()
	c.custom_minimum_size = size
	c.size = size
	if not interactive:
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c
