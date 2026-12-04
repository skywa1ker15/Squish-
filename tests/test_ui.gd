extends SceneTree
## UI smoke test: compiles every meta/UI script, instantiates every screen through the Router, presses every
## Button found recursively (pressed.emit()), and checks navigation happens without script errors.
## Run: godot --headless --path . -s res://tests/test_ui.gd

const MY_SCRIPTS := [
	"res://scripts/autoload/game_data.gd", "res://scripts/autoload/save_manager.gd",
	"res://scripts/autoload/progression.gd", "res://scripts/autoload/scene_router.gd",
	"res://scripts/autoload/notify.gd", "res://scripts/main.gd",
]

var _fails := 0


func _check(cond: bool, what: String) -> void:
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		print("FAIL ", what)


func _initialize() -> void:
	await process_frame
	# --- compile check (after autoloads exist)
	var files: Array = MY_SCRIPTS.duplicate()
	var d := DirAccess.open("res://scripts/ui")
	for f in d.get_files():
		if f.ends_with(".gd"):
			files.append("res://scripts/ui/" + f)
	for f in files:
		var s = ResourceLoader.load(f, "", ResourceLoader.CACHE_MODE_IGNORE)
		_check(s != null and s is GDScript and s.can_instantiate(), "compiles " + f)
	if OS.get_environment("COMPILE_ONLY") != "":
		quit(1 if _fails > 0 else 0)
		return
	await _run_screens()
	print("RESULT: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)


var Save: Node
var Router: Node
var Progress: Node
var Notify: Node
var _host: Node

const SCREENS := ["menu", "collection", "themes", "missions", "stats", "settings", "daily"]
const MENU_TARGETS := {"settings": "settings", "play": "game", "daily": "daily", "collection": "collection",
	"themes": "themes", "missions": "missions", "stats": "stats"}


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _fresh(screen: String, params: Dictionary = {}) -> Node:
	Router.goto(screen, params)
	await _frames(3)
	return Router.current


func _buttons_of(n: Node) -> Array:
	var out: Array = []
	for b in n.find_children("*", "BaseButton", true, false):
		if (b as BaseButton).is_visible_in_tree() and not (b as BaseButton).disabled:
			out.append(b)
	return out


func _dialog_buttons() -> Array:
	var out: Array = []
	for d in root.get_tree().get_nodes_in_group("ui_dialog"):
		for b in d.find_children("*", "BaseButton", true, false):
			out.append(b)
	return out


func _run_screens() -> void:
	Save = root.get_node("Save")
	Router = root.get_node("Router")
	Progress = root.get_node("Progress")
	Notify = root.get_node("Notify")
	Save.persist = false
	Save.reset_all()
	root.theme = UiKit.theme()
	_host = Node.new()
	root.add_child(_host)
	Router.set_host(_host)
	Router.instant = true
	# every screen instantiates
	for s in SCREENS:
		var n := await _fresh(s)
		_check(n != null and is_instance_valid(n) and Router.current_name == s, "screen '%s' instantiated" % s)
		_check(_buttons_of(n).size() > 0, "screen '%s' has buttons" % s)
	# main menu navigation
	var menu := await _fresh("menu")
	var named: Dictionary = menu.get_buttons()
	for k in MENU_TARGETS:
		menu = await _fresh("menu")
		named = menu.get_buttons()
		(named[k] as BaseButton).pressed.emit()
		await _frames(3)
		_check(Router.current_name == MENU_TARGETS[k], "menu %s -> %s (got %s)" % [k, MENU_TARGETS[k], Router.current_name])
		if k == "play":
			_check(Router.current_params.get("mode", "") == "endless", "PLAY passes endless mode")
		_check(not root.get_tree().paused and is_equal_approx(Engine.time_scale, 1.0) or Router.current_name == "game", "tree unpaused after nav")
	# press every button on every screen (fresh screen per press), confirming any dialog that opens
	Save.coins = 100000
	for s in SCREENS:
		var n := await _fresh(s)
		var count := _buttons_of(n).size()
		var pressed := 0
		for i in count:
			n = await _fresh(s)
			var bs := _buttons_of(n)
			if i >= bs.size():
				continue
			var b: BaseButton = bs[i]
			b.pressed.emit()
			pressed += 1
			await _frames(2)
			# walk through dialogs (confirm = last button) at most 3 deep
			for depth in 3:
				var db := _dialog_buttons()
				if db.is_empty():
					break
				var last: BaseButton = db[db.size() - 1]
				if last is Button and (last as Button).text.findn("QUIT") >= 0:
					last = db[0]
				last.pressed.emit()
				await _frames(12)
			Notify.clear_all()
			if Router.current_name == "game":
				await _frames(2)
		_check(pressed == count, "pressed all %d buttons on '%s'" % [count, s])
	# header back buttons go to the menu
	for s in SCREENS.slice(1):
		var n := await _fresh(s)
		var back := n.find_child("Back", true, false) as BaseButton
		_check(back != null, "'%s' has a back button" % s)
		if back != null:
			back.pressed.emit()
			await _frames(3)
			_check(Router.current_name == "menu", "'%s' back -> menu" % s)
	# Android back
	for s in SCREENS.slice(1):
		await _fresh(s)
		Router.handle_back()
		await _frames(3)
		_check(Router.current_name == "menu", "android back on '%s' -> menu" % s)
	await _fresh("menu")
	Router.handle_back()
	await _frames(3)
	_check(root.get_tree().get_nodes_in_group("ui_dialog").size() == 1 and Router.current_name == "menu", "back on menu asks to quit")
	Router.handle_back()
	await _frames(20)
	_check(root.get_tree().get_nodes_in_group("ui_dialog").size() == 0, "back closes the quit dialog")
	# daily PLAY
	var daily := await _fresh("daily")
	daily.play_button.pressed.emit()
	await _frames(3)
	_check(Router.current_name == "game" and Router.current_params.get("mode", "") == "daily", "daily PLAY -> game daily")
	# daily claim
	Save.reset_all()
	daily = await _fresh("daily")
	var c0: int = Save.coins
	daily.claim_button.pressed.emit()
	await _frames(3)
	_check(Save.coins > c0 and not Progress.can_claim_daily_reward(), "daily CLAIM pays and locks")
	_check(daily.claim_button.disabled, "claim button disabled after claim")
	# collection: buy flow, insufficient coins, equip
	Save.reset_all()
	var col := await _fresh("collection")
	var lime_card: Button = null
	for c in col.get_cards():
		if c.item_id == "lime":
			lime_card = c
	lime_card.pressed.emit()
	await _frames(3)
	_check(_dialog_buttons().is_empty() and not Save.is_owned("skin", "lime"), "insufficient coins: no buy dialog")
	Save.add_coins(500)
	lime_card.pressed.emit()
	await _frames(3)
	var db := _dialog_buttons()
	_check(db.size() == 2, "buy confirm dialog")
	db[1].pressed.emit()
	await _frames(15)
	_check(Save.is_owned("skin", "lime") and Save.coins == 400, "bought via dialog")
	Notify.clear_all()
	lime_card.pressed.emit()
	await _frames(3)
	_check(Save.equipped("skin") == "lime", "tap owned card equips")
	# collection tabs build the right kinds
	for i in 4:
		col.tab_bar.select(i, true)
		await _frames(2)
		var kinds := {}
		for c in col.get_cards():
			kinds[c.kind] = true
		_check(kinds.size() == 1 and col.get_cards().size() == GameData_items(col.get_cards()[0].kind), "collection tab %d" % i)
	# settings live apply
	var st := await _fresh("settings")
	var vib_before: bool = Save.get_setting("vibration")
	st.toggles["vibration"].pressed.emit()
	_check(Save.get_setting("vibration") == (not vib_before), "vibration toggle writes setting")
	st.sliders["music_volume"].value_changed.emit(0.25)
	_check(is_equal_approx(float(Save.get_setting("music_volume")), 0.25), "music slider writes setting")
	# themes equip
	Save.own("theme", "ocean")
	var th := await _fresh("themes")
	for c in th.get_cards():
		if c.item_id == "ocean":
			c.pressed.emit()
	await _frames(2)
	_check(Save.equipped("theme") == "ocean", "theme equip")
	# missions tabs
	var ms := await _fresh("missions")
	ms.tab_bar.select(1, true)
	await _frames(2)
	_check(ms.tab_bar.current == 1, "missions -> achievements tab")
	Router.goto("menu")
	await _frames(5)


func GameData_items(kind: String) -> int:
	return root.get_node("GameData").items(kind).size()
