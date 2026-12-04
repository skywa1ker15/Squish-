extends Node
## Root of scenes/main.tscn. Applies the UI theme, hosts the screens, then Router.goto("menu").


func _ready() -> void:
	get_tree().root.theme = UiKit.theme()
	get_tree().set_auto_accept_quit(true)
	get_tree().set_quit_on_go_back(false)
	Router.set_host(self)
	Audio.apply_settings()
	Router.goto("menu")
