extends Control
## Chest opening overlay. Takes already-granted chest results (Progress.open_free_chest / open_chest / buy_chest,
## which apply the rewards immediately) and plays the reveal:
## chest drops in -> shakes harder x3 with a building glow -> lid bursts open with rays + confetti ->
## Goo, tokens and the item (live preview, NEW or DUPLICATE -> coins) pop out. Several results play in a row.
## Tap anywhere during the build-up to skip ahead. Lives in "ui_dialog" so Android back / Router close it.

signal closed

const ChestArt := preload("res://scripts/ui/chest_art.gd")
const RaysScript := preload("res://scripts/ui/rays.gd")
const ConfettiScript := preload("res://scripts/ui/confetti.gd")
const ItemPreview := preload("res://scripts/ui/item_preview.gd")

var results: Array = []
var collect_button: Button
var equip_button: Button

var _index := 0
var _dim: ColorRect
var _rays: RaysScript
var _confetti: ConfettiScript
var _chest: Control
var _title: Label
var _hint: Label
var _reveal: Control
var _tween: Tween
var _phase := 0            # 0 build-up, 1 revealed
var _closing := false


## results: one result dict or an Array of them. Returns the overlay ({} results -> nothing is shown).
static func open(parent: Node, res) -> Control:
	var list: Array = res if res is Array else [res]
	var clean: Array = []
	for r in list:
		if r is Dictionary and not (r as Dictionary).is_empty():
			clean.append(r)
	if clean.is_empty():
		return null
	var o: Control = (load("res://scripts/ui/chest_overlay.gd") as GDScript).new()
	o.results = clean
	parent.add_child(o)
	return o


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	z_index = 40
	add_to_group("ui_dialog")


func _ready() -> void:
	_dim = ColorRect.new()
	_dim.color = Color(0.16, 0.04, 0.2, 0.0)
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_dim)
	_rays = RaysScript.new()
	_rays.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rays.modulate.a = 0.0
	_rays.speed = 0.2
	add_child(_rays)
	_confetti = ConfettiScript.new()
	_confetti.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_confetti)
	var tw := create_tween()
	tw.tween_property(_dim, "color:a", 0.86, 0.22)
	tw.parallel().tween_property(_rays, "modulate:a", 1.0, 0.4)
	_play(_index)


func _gui_input(e: InputEvent) -> void:
	if _phase != 0:
		return
	if (e is InputEventScreenTouch and e.pressed) or (e is InputEventMouseButton and e.pressed):
		_skip()


func _vs() -> Vector2:
	return get_viewport().get_visible_rect().size


func _res() -> Dictionary:
	return results[_index]


func _type_color() -> Color:
	var t := str(_res().get("type", "common"))
	return GameData.CHESTS.get(t, GameData.CHESTS["common"])["color"]


# ================================================================================================ build-up

func _play(i: int) -> void:
	_index = i
	_phase = 0
	var vs := _vs()
	var col := _type_color()
	_rays.color = Color(col.lightened(0.5), 0.14)
	_rays.speed = 0.2
	var t := str(_res().get("type", "common"))
	var src := str(_res().get("source", ""))
	_title = UiKit.title_label(("FREE " if src == "free" else "") + str(GameData.CHESTS.get(t, GameData.CHESTS["common"])["name"]).to_upper(), 60)
	_title.position = Vector2(0, vs.y * 0.17)
	_title.size = Vector2(vs.x, 80)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_title)
	move_child(_title, _confetti.get_index())
	UiKit.pop_in(_title, 0.05)
	if results.size() > 1:
		var cnt := UiKit.label("%d / %d" % [i + 1, results.size()], 28, Color.WHITE, 6, Color(UiKit.C_OUTLINE, 0.6))
		cnt.size = Vector2(vs.x, 40)
		cnt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_title.add_child(cnt)
		cnt.position = Vector2(0, 84)
	var cs := 360.0
	_chest = ChestArt.make(col, cs)
	_chest.pivot_offset = Vector2(cs * 0.5, cs * 0.9)
	_chest.position = Vector2((vs.x - cs) * 0.5, vs.y * 0.5 - cs * 0.55)
	add_child(_chest)
	move_child(_chest, _confetti.get_index())
	_hint = UiKit.label("Tap to open!", 30, Color.WHITE, 6, Color(UiKit.C_OUTLINE, 0.6))
	_hint.position = Vector2(0, vs.y * 0.5 + cs * 0.5)
	_hint.size = Vector2(vs.x, 50)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_hint)
	Audio.play_sfx("whoosh", 0.9)
	var land_y := _chest.position.y
	_chest.position.y = -cs
	_tween = create_tween()
	_tween.tween_property(_chest, "position:y", land_y, 0.38).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_tween.tween_callback(func() -> void:
		Audio.play_sfx("squish", 0.9)
		Audio.haptic("light"))
	_tween.tween_property(_chest, "scale", Vector2(1.18, 0.82), 0.07)
	_tween.tween_property(_chest, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	# three shakes, each stronger, glow building up
	for k in 3:
		var amp := 0.07 + k * 0.05
		_tween.tween_interval(0.16)
		_tween.tween_callback(func() -> void:
			Audio.play_sfx("boing", 0.9 + k * 0.2)
			Audio.haptic("light"))
		for s in 4:
			_tween.tween_property(_chest, "rotation", amp * (1.0 if s % 2 == 0 else -1.0), 0.05).set_trans(Tween.TRANS_SINE)
		_tween.parallel().tween_property(_chest, "glow", 0.3 + k * 0.35, 0.2)
		_tween.tween_property(_chest, "rotation", 0.0, 0.05)
		_tween.parallel().tween_property(_chest, "scale", Vector2(1.04 + k * 0.03, 0.96 - k * 0.02), 0.05)
		_tween.tween_property(_chest, "scale", Vector2.ONE, 0.08)
	_tween.tween_property(_chest, "scale", Vector2(0.86, 1.14), 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	_tween.tween_callback(_burst)


func _skip() -> void:
	if _phase != 0 or _chest == null:
		return
	if _tween and _tween.is_valid():
		_tween.kill()
	_burst()


func _burst() -> void:
	if _phase != 0:
		return
	_phase = 1
	var res := _res()
	var vs := _vs()
	var col := _type_color()
	var item: Dictionary = res.get("item", {})
	var rc := GameData.rarity_color(str(item.get("rarity", "common"))) if not item.is_empty() else col
	Audio.play_sfx("chest_open")
	Audio.haptic("success")
	if is_instance_valid(_hint):
		_hint.queue_free()
	_chest.rotation = 0.0
	var center := _chest.position + _chest.size * Vector2(0.5, 0.45)
	var pal := [col, rc, col.lightened(0.5), Color.WHITE, Color("ffd23f")]
	_confetti.burst(center, 120 if str(res.get("type", "")) != "common" else 80, 1500.0, pal)
	_confetti.burst(Vector2(vs.x * 0.1, vs.y * 0.62), 22, 900.0, pal)
	_confetti.burst(Vector2(vs.x * 0.9, vs.y * 0.62), 22, 900.0, pal)
	_rays.color = Color(rc.lightened(0.45), 0.34)
	_rays.speed = 0.38
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_chest, "open", 1.0, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_chest, "scale", Vector2(1.1, 0.92), 0.1)
	tw.chain().tween_property(_chest, "scale", Vector2(0.72, 0.72), 0.45).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(_chest, "position:y", vs.y - _chest.size.y * 0.96 - UiKit.safe_margins(get_viewport()).w - 170.0, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(_title, "modulate:a", 0.0, 0.2)
	_build_reveal(res)


# ================================================================================================ reveal

func _build_reveal(res: Dictionary) -> void:
	var vs := _vs()
	var item: Dictionary = res.get("item", {})
	var has_item := not item.is_empty()
	var new_item := bool(res.get("item_new", false))
	var dupe := int(res.get("dupe_coins", 0))
	var base_coins := int(res.get("base_coins", int(res.get("coins", 0)) - dupe))
	var tokens := int(res.get("tokens", 0))
	_reveal = VBoxContainer.new()
	_reveal.position = Vector2(0, UiKit.safe_margins(get_viewport()).y + 70)
	_reveal.size = Vector2(vs.x, vs.y * 0.66)
	_reveal.alignment = BoxContainer.ALIGNMENT_CENTER
	_reveal.add_theme_constant_override("separation", 14)
	_reveal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_reveal)
	move_child(_reveal, _confetti.get_index())
	var anim: Array = []
	if has_item:
		var kind := str(item["kind"])
		var id := str(item["id"])
		var rc := GameData.rarity_color(str(item.get("rarity", "common")))
		var head_txt := ("NEW %s!" % str(GameData.KIND_NAMES.get(kind, kind)).to_upper()) if new_item else "DUPLICATE"
		var head := UiKit.chip(head_txt, rc if new_item else UiKit.C_MUTED, Color.WHITE, "sparkle" if new_item else "coin", 30)
		head.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_reveal.add_child(head)
		var frame := PanelContainer.new()
		var fsb := StyleBoxFlat.new()
		fsb.bg_color = rc.lightened(0.8)
		fsb.set_corner_radius_all(44)
		fsb.border_color = Color.WHITE
		fsb.set_border_width_all(8)
		fsb.shadow_color = Color(rc.darkened(0.5), 0.35)
		fsb.shadow_size = 22
		fsb.anti_aliasing_size = 1.2
		frame.add_theme_stylebox_override("panel", fsb)
		frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		frame.clip_contents = kind == "theme" or kind == "trail" or kind == "effect"
		frame.add_child(ItemPreview.make(kind, id, Vector2(360, 300), true))
		_reveal.add_child(frame)
		var nm := UiKit.title_label(str(item.get("name", id)), 52)
		_reveal.add_child(nm)
		var rr := UiKit.chip(str(item.get("rarity", "")).to_upper(), Color.WHITE, rc.darkened(0.15), "star", 24)
		rr.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_reveal.add_child(rr)
		UiKit.drop_in(frame, 0.12)
		anim.append_array([head, nm, rr])
		if new_item:
			Audio.play_sfx("item_unlock")
		else:
			Audio.play_sfx("chest_reveal")
	else:
		Audio.play_sfx("chest_reveal")
		var big := UiKit.make_icon("coin", 200)
		big.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_reveal.add_child(big)
		UiKit.drop_in(big, 0.1)
	# loot chips
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reveal.add_child(row)
	if base_coins > 0:
		var cc := UiKit.chip("+%s Goo" % UiKit.fmt(base_coins), Color("ffb020"), Color.WHITE, "coin", 30)
		row.add_child(cc)
		anim.append(cc)
	if dupe > 0:
		var dc := UiKit.chip("+%s dupe" % UiKit.fmt(dupe), UiKit.C_CORAL, Color.WHITE, "coin", 30)
		row.add_child(dc)
		anim.append(dc)
	if tokens > 0:
		var tc := UiKit.chip("+%d token%s" % [tokens, "s" if tokens > 1 else ""], UiKit.C_GRAPE, Color.WHITE, "capsule", 30)
		row.add_child(tc)
		anim.append(tc)
	UiKit.stagger_in(anim, 0.18, 0.08)
	if int(res.get("coins", 0)) > 0:
		Audio.play_sfx("coin_fly")
	# buttons (bottom)
	var brow := HBoxContainer.new()
	brow.alignment = BoxContainer.ALIGNMENT_CENTER
	brow.add_theme_constant_override("separation", 18)
	var sm := UiKit.safe_margins(get_viewport())
	brow.position = Vector2(0, vs.y - sm.w - 150)
	brow.size = Vector2(vs.x, 110)
	add_child(brow)
	_reveal.set_meta("buttons", brow)
	equip_button = null
	if has_item and new_item:
		var kind := str(item["kind"])
		var id := str(item["id"])
		equip_button = UiKit.icon_text_button("check", "EQUIP", "accent", 34, Vector2(230, 104))
		equip_button.name = "Equip"
		equip_button.pressed.connect(func() -> void:
			Save.equip(kind, id)
			Audio.play_sfx("ui_toggle", 1.15)
			_next())
		brow.add_child(equip_button)
	var last := _index >= results.size() - 1
	collect_button = UiKit.button("COLLECT" if last else "NEXT", "primary", 36, Vector2(250, 104))
	collect_button.name = "Collect"
	collect_button.pressed.connect(_next)
	brow.add_child(collect_button)
	UiKit.stagger_in(brow.get_children(), 0.35, 0.06)


func _clear_stage() -> void:
	for n in [_reveal, _chest, _title, _hint]:
		if n != null and is_instance_valid(n):
			if n is Node and (n as Node).has_meta("buttons"):
				var b: Node = (n as Node).get_meta("buttons")
				if is_instance_valid(b):
					b.queue_free()
			(n as Node).queue_free()
	_reveal = null
	_chest = null
	_title = null
	_hint = null


func _next() -> void:
	if _closing:
		return
	if _index < results.size() - 1:
		_clear_stage()
		_play(_index + 1)
	else:
		close()


## Back / close: during the build-up skip to the reveal, otherwise move on.
func cancel() -> void:
	if _closing:
		return
	if _phase == 0:
		_skip()
		return
	_next()


func close() -> void:
	if _closing:
		return
	_closing = true
	remove_from_group("ui_dialog")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.18)
	tw.tween_callback(func() -> void:
		closed.emit()
		queue_free())
