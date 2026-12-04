extends SceneTree
## Screenshots of overlays: unlock card + toasts over the collection, and a buy dialog.

func _initialize() -> void:
	await process_frame
	root.theme = UiKit.theme()
	var Save = root.get_node("Save")
	var Router = root.get_node("Router")
	var Notify = root.get_node("Notify")
	Save.persist = false
	Save.coins = 900
	var host := Node.new()
	root.add_child(host)
	Router.set_host(host)
	Router.instant = true
	Router.goto("collection")
	for f in 20:
		await process_frame
	Notify.toast("You need 120 more Goo", Color("ff7a59"), "coin")
	Notify.mission_complete("Collect 60 droplets in one run", 45)
	Notify.achievement("Combo Crafter", "Reach a 25x combo  ·  +75 Goo")
	for f in 50:
		await process_frame
	root.get_texture().get_image().save_png("/tmp/claude-0/s/876931534889/scratchpad/overlay_toasts.png")
	Notify.unlock("skin", "cosmic")
	for f in 70:
		await process_frame
	root.get_texture().get_image().save_png("/tmp/claude-0/s/876931534889/scratchpad/overlay_unlock.png")
	Notify.clear_all()
	var scr = Router.current
	scr._confirm_buy("skin", "seaglass")
	for f in 40:
		await process_frame
	root.get_texture().get_image().save_png("/tmp/claude-0/s/876931534889/scratchpad/overlay_dialog.png")
	print("saved overlays")
	quit(0)
