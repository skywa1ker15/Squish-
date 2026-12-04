extends "res://scripts/ui/screen_base.gd"
## Themes: live ThemePreview cards in a 2-column grid; buy (confirm) / equip. The backdrop follows the selection.

const ThemeCard := preload("res://scripts/ui/theme_card.gd")
const ItemPreview := preload("res://scripts/ui/item_preview.gd")

var _cards: Array = []
var _counter: Label


func _build() -> void:
	add_header("THEMES")
	_counter = UiKit.label("", 26, Color.WHITE, 8, Color(UiKit.C_OUTLINE, 0.8))
	_counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_counter)
	var box := add_scroll(18)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 20)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	grid.mouse_filter = Control.MOUSE_FILTER_PASS
	box.add_child(grid)
	var w := floorf((get_viewport().get_visible_rect().size.x - PAD * 2.0 - 8.0 - 18.0) / 2.0)
	var i := 0
	for it in GameData.items("theme"):
		var card: Button = ThemeCard.new()
		card.setup(it["id"], Vector2(w, floorf(w * 1.32)))
		scroll_safe(card)
		card.pressed.connect(_on_card.bind(card))
		grid.add_child(card)
		_cards.append(card)
		UiKit.pop_in(card, 0.05 + i * 0.04)
		i += 1
	_update_counter()
	Save.coins_changed.connect(func(_c: int) -> void: _refresh())
	Save.equipped_changed.connect(func(k: String, id: String) -> void:
		_refresh()
		if k == "theme":
			backdrop.set_theme_id(id))
	Progress.item_unlocked.connect(func(_k: String, _i: String) -> void: _refresh())


func _refresh() -> void:
	for c in _cards:
		if is_instance_valid(c):
			c.refresh()
	_update_counter()


func _update_counter() -> void:
	var owned := 0
	for it in GameData.items("theme"):
		if Save.is_owned("theme", it["id"]):
			owned += 1
	_counter.text = "%d / %d unlocked" % [owned, GameData.items("theme").size()]


func _on_card(card: Button) -> void:
	if was_drag(card):
		return
	var id: String = card.item_id
	var it: Dictionary = GameData.get_item("theme", id)
	if Save.is_owned("theme", id):
		if Save.equipped("theme") != id:
			Save.equip("theme", id)
			Audio.play_sfx("ui_toggle", 1.15)
			card.refresh()
			card.celebrate()
		return
	if str(it.get("unlock", "coins")) != "coins":
		Audio.play_sfx("error")
		Notify.toast(GameData.unlock_text(it), GameData.rarity_color(it.get("rarity", "common")), "lock")
		UiKit.shake(card, 10.0)
		return
	var price := int(it.get("price", 0))
	if Save.coins < price:
		Audio.play_sfx("error")
		Audio.haptic("fail")
		Notify.toast("You need %s more Goo" % UiKit.fmt(price - Save.coins), UiKit.C_CORAL, "coin")
		UiKit.shake(card, 12.0)
		return
	Audio.play_sfx("ui_click")
	var frame := PanelContainer.new()
	var fsb := StyleBoxFlat.new()
	fsb.bg_color = Color.WHITE
	fsb.set_corner_radius_all(30)
	frame.add_theme_stylebox_override("panel", fsb)
	frame.clip_contents = true
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(440, 300)
	holder.clip_contents = true
	var bd: ColorRect = BackdropScript.new()
	holder.add_child(bd)
	bd.set_theme_id(id)
	bd.set_vignette(0.0)
	holder.add_child(ItemPreview.make("theme", id, Vector2(440, 300)))
	frame.add_child(holder)
	dialog("Unlock %s?" % it.get("name", id), str(it.get("desc", "")), [
		["CANCEL", "secondary", Callable()],
		[UiKit.fmt(price), "gold", func() -> void: _buy(id), "coin"],
	], frame)


func _buy(id: String) -> void:
	if Save.purchase("theme", id):
		Audio.play_sfx("purchase")
		Audio.haptic("success")
		Progress.notify_item_acquired("theme", id)
		Notify.unlock("theme", id)
		confetti_burst(get_viewport().get_visible_rect().size * Vector2(0.5, 0.45), 60)
		_refresh()
	else:
		Audio.play_sfx("error")


func get_cards() -> Array:
	return _cards
