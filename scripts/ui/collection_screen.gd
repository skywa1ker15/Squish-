extends "res://scripts/ui/screen_base.gd"
## Collection: tabs skins / hats / eyes / trails / effects; grid of live-preview cards; buy (confirm) / equip.
## Items acquired since the tab was last viewed carry a NEW ribbon (cleared once seen).

const CardScript := preload("res://scripts/ui/item_card.gd")
const TabBarScript := preload("res://scripts/ui/tab_bar.gd")
const ItemPreview := preload("res://scripts/ui/item_preview.gd")

const TABS := [["SKINS", "shirt", "skin"], ["HATS", "hat", "hat"], ["EYES", "eye", "eyes"], ["TRAILS", "sparkle", "trail"], ["FX", "star", "effect"]]

var tab_bar: PanelContainer
var _grid: GridContainer
var _scroll_box: VBoxContainer
var _kind := "skin"
var _cards: Array = []
var _counter: Label


func _build() -> void:
	add_header("COLLECTION")
	var start := 0
	if params.has("tab"):
		for i in TABS.size():
			if TABS[i][2] == params["tab"] or TABS[i][0].to_lower() == str(params["tab"]):
				start = i
	tab_bar = TabBarScript.new()
	var specs: Array = []
	for t in TABS:
		specs.append([t[0], t[1]])
	tab_bar.setup(specs, start)
	tab_bar.tab_changed.connect(_on_tab)
	column.add_child(tab_bar)
	UiKit.pop_in(tab_bar, 0.08)
	_counter = UiKit.label("", 26, Color.WHITE, 8, Color(UiKit.C_OUTLINE, 0.8))
	_counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_counter)
	_scroll_box = add_scroll(18)
	_grid = GridContainer.new()
	_grid.columns = 3
	_grid.add_theme_constant_override("h_separation", 16)
	_grid.add_theme_constant_override("v_separation", 18)
	_grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_grid.mouse_filter = Control.MOUSE_FILTER_PASS
	_scroll_box.add_child(_grid)
	_show(TABS[start][2])
	Save.coins_changed.connect(func(_c: int) -> void: _refresh_cards())
	Save.equipped_changed.connect(func(_k: String, _i: String) -> void: _refresh_cards())
	Progress.item_unlocked.connect(func(_k: String, _i: String) -> void: _refresh_cards())


func _on_tab(i: int) -> void:
	_show(TABS[i][2])


func _show(kind: String) -> void:
	_kind = kind
	for c in _cards:
		c.queue_free()
	_cards.clear()
	var w := (get_viewport().get_visible_rect().size.x - PAD * 2.0 - 8.0 - 32.0) / 3.0
	var card_size := Vector2(floorf(w), floorf(w * 1.3))
	var i := 0
	for it in GameData.items(kind):
		var card: Button = CardScript.new()
		card.setup(kind, it["id"], card_size)
		scroll_safe(card)
		card.pressed.connect(_on_card.bind(card))
		_grid.add_child(card)
		_cards.append(card)
		UiKit.pop_in(card, 0.05 + i * 0.025)
		i += 1
	_update_counter()
	if Save.has_method("mark_seen"):
		Save.mark_seen(kind)


func _update_counter() -> void:
	var owned := 0
	var all := GameData.items(_kind)
	for it in all:
		if Save.is_owned(_kind, it["id"]):
			owned += 1
	_counter.text = "%d / %d collected" % [owned, all.size()]


func _refresh_cards() -> void:
	for c in _cards:
		if is_instance_valid(c):
			c.refresh()
	_update_counter()


func _on_card(card: Button) -> void:
	if was_drag(card):
		return
	var kind: String = card.kind
	var id: String = card.item_id
	var it: Dictionary = GameData.get_item(kind, id)
	if Save.is_owned(kind, id):
		if Save.equipped(kind) != id:
			Save.equip(kind, id)
			Audio.play_sfx("ui_toggle", 1.15)
			card.refresh()
			card.celebrate()
		elif card.preview is BlobPreview:
			(card.preview as BlobPreview).jiggle(0.7)
		return
	var unlock := str(it.get("unlock", "coins"))
	if unlock != "coins":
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
	_confirm_buy(kind, id)


func _confirm_buy(kind: String, id: String) -> void:
	var it: Dictionary = GameData.get_item(kind, id)
	var price := int(it.get("price", 0))
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	var frame := PanelContainer.new()
	var fsb := StyleBoxFlat.new()
	fsb.bg_color = GameData.rarity_color(it.get("rarity", "common")).lightened(0.8)
	fsb.set_corner_radius_all(36)
	fsb.anti_aliasing_size = 1.2
	frame.add_theme_stylebox_override("panel", fsb)
	frame.clip_contents = true
	frame.add_child(ItemPreview.make(kind, id, Vector2(320, 260)))
	frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	content.add_child(frame)
	var rar := UiKit.chip(str(it.get("rarity", "common")).to_upper(), GameData.rarity_color(it.get("rarity", "common")), Color.WHITE, "", 22)
	rar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	content.add_child(rar)
	dialog("Buy %s?" % it.get("name", id), "", [
		["CANCEL", "secondary", Callable()],
		[UiKit.fmt(price), "gold", func() -> void: _buy(kind, id), "coin"],
	], content)


func _buy(kind: String, id: String) -> void:
	if Save.purchase(kind, id):
		Audio.play_sfx("purchase")
		Audio.haptic("success")
		Progress.notify_item_acquired(kind, id)
		Notify.unlock(kind, id)
		confetti_burst(get_viewport().get_visible_rect().size * Vector2(0.5, 0.45), 60)
		_refresh_cards()
	else:
		Audio.play_sfx("error")


## Test hook
func get_cards() -> Array:
	return _cards
