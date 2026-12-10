extends Node
## Autoload "Router" — screen navigation with an animated goo-wipe transition.
## Screens are plain scripts instantiated with .new(); if the screen has setup(params) it is called before add_child.
## Registry:
##   "menu"       res://scripts/ui/main_menu.gd           (Control)
##   "game"       res://scripts/game/game.gd              (Node2D)  params {"mode": "endless"|"daily"}
##   "collection" res://scripts/ui/collection_screen.gd   (Control) skins / eyes / trails / effects
##   "themes"     res://scripts/ui/themes_screen.gd       (Control)
##   "missions"   res://scripts/ui/missions_screen.gd     (Control) missions + achievements
##   "stats"      res://scripts/ui/stats_screen.gd        (Control)
##   "settings"   res://scripts/ui/settings_screen.gd     (Control)
##   "daily"      res://scripts/ui/daily_screen.gd        (Control) daily challenge + 7-day reward calendar
## Android back: Router forwards to current screen's `on_back() -> bool` (true = handled), else goes to "menu".

signal screen_changed(name: String)

const SCREENS := {
	"menu": "res://scripts/ui/main_menu.gd",
	"game": "res://scripts/game/game.gd",
	"collection": "res://scripts/ui/collection_screen.gd",
	"themes": "res://scripts/ui/themes_screen.gd",
	"missions": "res://scripts/ui/missions_screen.gd",
	"stats": "res://scripts/ui/stats_screen.gd",
	"settings": "res://scripts/ui/settings_screen.gd",
	"daily": "res://scripts/ui/daily_screen.gd",
	# v1.2
	"world_map": "res://scripts/ui/world_map_screen.gd",
	"pass": "res://scripts/ui/pass_screen.gd",
	"shop": "res://scripts/ui/shop_screen.gd",
}
const COVER_TIME := 0.34
const REVEAL_TIME := 0.42
## Wipe colour per destination (cohesive with the candy palette).
const WIPE_COLORS := {
	"menu": Color("ff6fa8"), "game": Color("ff6fa8"), "collection": Color("9b6bff"), "themes": Color("5ab8ff"),
	"missions": Color("3fd8b4"), "stats": Color("ff7a59"), "settings": Color("b07cff"), "daily": Color("ffb52e"),
	"world_map": Color("3fb8ff"), "pass": Color("ffb31a"), "shop": Color("ff8a3d"),
}

var current_name := ""
var current_params: Dictionary = {}
var current: Node = null
## Where screens are parented (main.gd registers itself); falls back to the tree root.
var host: Node = null
## Skip animations (tests).
var instant := false

var _layer: CanvasLayer
var _wipe: ColorRect
var _mat: ShaderMaterial
var _busy := false
var _queued: Array = []
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	_layer = CanvasLayer.new()
	_layer.layer = 100
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_layer)
	_wipe = ColorRect.new()
	_wipe.set_anchors_preset(Control.PRESET_FULL_RECT)
	_wipe.mouse_filter = Control.MOUSE_FILTER_STOP
	_wipe.visible = false
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://assets/shaders/transition.gdshader")
	_wipe.material = _mat
	_layer.add_child(_wipe)


func set_host(n: Node) -> void:
	host = n


func is_transitioning() -> bool:
	return _busy


func goto(screen: String, params: Dictionary = {}) -> void:
	if not SCREENS.has(screen):
		push_error("Router: unknown screen '%s'" % screen)
		screen = "menu"
	if _busy:
		_queued = [screen, params]
		return
	_busy = true
	_navigate(screen, params)


func _navigate(screen: String, params: Dictionary) -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	_close_dialogs()
	var col: Color = WIPE_COLORS.get(screen, Color("ff6fa8"))
	if current == null:
		# first screen after boot: reveal from the splash colour for a seamless start
		col = ProjectSettings.get_setting("application/boot_splash/bg_color", col)
	_mat.set_shader_parameter("color", col)
	_mat.set_shader_parameter("seed", _rng.randf() * 10.0)
	var vs := get_viewport().get_visible_rect().size
	_mat.set_shader_parameter("aspect", vs.x / maxf(vs.y, 1.0))
	var animate := not instant and DisplayServer.get_name() != "headless"
	if current != null and is_instance_valid(current) and animate:
		# cover from the last touch point (feels like the goo bursts out of the button)
		var mp := get_viewport().get_mouse_position()
		var c := Vector2(clampf(mp.x / vs.x, 0.1, 0.9), clampf(mp.y / vs.y, 0.1, 0.9))
		if mp == Vector2.ZERO:
			c = Vector2(0.5, 0.6)
		_mat.set_shader_parameter("center", c)
		_wipe.visible = true
		Audio.play_sfx("whoosh", _rng.randf_range(0.95, 1.08), -4.0)
		var tw := create_tween()
		tw.tween_method(_set_progress, 0.0, 1.0, COVER_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		await tw.finished
	elif animate:
		_set_progress(1.0)
		_wipe.visible = true
	_swap(screen, params)
	if animate:
		await get_tree().process_frame
		await get_tree().process_frame
		_mat.set_shader_parameter("center", Vector2(0.5, 0.5))
		var tw2 := create_tween()
		tw2.tween_method(_set_reveal, 1.0, 0.0, REVEAL_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		await tw2.finished
	_wipe.visible = false
	_busy = false
	if _queued.size() == 2:
		var q := _queued
		_queued = []
		goto(q[0], q[1])


func _set_progress(v: float) -> void:
	_mat.set_shader_parameter("progress", v)


## Reveal: the goo shrinks back toward the centre (the new screen appears around it).
func _set_reveal(v: float) -> void:
	_mat.set_shader_parameter("progress", v)


func _swap(screen: String, params: Dictionary) -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	if current != null and is_instance_valid(current):
		current.queue_free()
		if current.get_parent() != null:
			current.get_parent().remove_child(current)
	current = null
	var parent: Node = host if host != null and is_instance_valid(host) else get_tree().root
	var scr := load(SCREENS[screen]) as GDScript
	var node: Node = null
	if scr != null and scr.can_instantiate():
		node = scr.new()
	if node == null:
		push_error("Router: failed to instantiate '%s'" % screen)
		if screen != "menu":
			_swap("menu", {})
		return
	node.name = screen.capitalize().replace(" ", "")
	if node.has_method("setup"):
		node.setup(params)
	current_name = screen
	current_params = params
	current = node
	parent.add_child(node)
	if screen != "game":
		Audio.play_music("menu")
	screen_changed.emit(screen)


func back() -> void:
	goto("menu")


## Android back / Esc handling.
func handle_back() -> void:
	if _busy:
		return
	if Notify.has_method("close_top_card") and Notify.close_top_card():
		Audio.play_sfx("ui_back")
		return
	var dlg := _top_dialog()
	if dlg != null:
		if dlg.has_method("cancel"):
			dlg.cancel()
		else:
			dlg.queue_free()
		Audio.play_sfx("ui_back")
		return
	if current != null and is_instance_valid(current) and current.has_method("on_back"):
		if bool(current.on_back()):
			return
	if current_name != "menu":
		Audio.play_sfx("ui_back")
		goto("menu")


func _top_dialog() -> Node:
	var best: Node = null
	for d in get_tree().get_nodes_in_group("ui_dialog"):
		if is_instance_valid(d) and d.is_inside_tree():
			best = d
	return best


func _close_dialogs() -> void:
	for d in get_tree().get_nodes_in_group("ui_dialog"):
		if is_instance_valid(d):
			d.queue_free()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		handle_back()


func _unhandled_input(event: InputEvent) -> void:
	# desktop convenience: Esc acts as Android back outside gameplay (the game handles its own Esc → pause)
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.keycode == KEY_ESCAPE and current_name != "game":
		get_viewport().set_input_as_handled()
		handle_back()
