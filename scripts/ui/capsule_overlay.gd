extends Control
## Goo Capsule overlay (opened from the main menu machine). Spend earned Goo (or a capsule token from levelling up)
## for a random cosmetic you don't own yet — never a duplicate, odds shown up front, no real money anywhere.
## Reveal: knob turns + machine rattles -> capsule (rarity colour) pops out and lands -> wobbles x3 -> bursts
## open with rays + confetti -> live preview of the item with EQUIP / OPEN ANOTHER.
## Lives in the "ui_dialog" group so Android back / Router close it like a dialog.

signal closed

const MachineScript := preload("res://scripts/ui/capsule_machine.gd")
const BallScript := preload("res://scripts/ui/capsule_ball.gd")
const RaysScript := preload("res://scripts/ui/rays.gd")
const ConfettiScript := preload("res://scripts/ui/confetti.gd")
const ItemPreview := preload("res://scripts/ui/item_preview.gd")

var machine: MachineScript
var open_button: Button
var token_button: Button
var close_button: Button
var last_result: Dictionary = {}

var _dim: ColorRect
var _stage: Control          # machine page
var _reveal: Control         # reveal page
var _rays: RaysScript
var _confetti: ConfettiScript
var _ball: BallScript
var _odds_box: HBoxContainer
var _info: Label
var _busy := false
var _closing := false


static func open(parent: Node) -> Control:
	var o: Control = (load("res://scripts/ui/capsule_overlay.gd") as GDScript).new()
	parent.add_child(o)
	return o


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	z_index = 40
	add_to_group("ui_dialog")


func _ready() -> void:
	var vs := get_viewport().get_visible_rect().size
	_dim = ColorRect.new()
	_dim.color = Color(0.2, 0.04, 0.18, 0.0)
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_dim)
	_rays = RaysScript.new()
	_rays.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rays.modulate.a = 0.0
	_rays.color = Color(1, 0.85, 0.95, 0.16)
	_rays.speed = 0.18
	add_child(_rays)
	_build_stage(vs)
	_confetti = ConfettiScript.new()
	_confetti.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_confetti)
	var tw := create_tween()
	tw.tween_property(_dim, "color:a", 0.84, 0.22)
	tw.parallel().tween_property(_rays, "modulate:a", 1.0, 0.4)
	_refresh()


func _build_stage(vs: Vector2) -> void:
	_stage = VBoxContainer.new()
	_stage.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stage.alignment = BoxContainer.ALIGNMENT_CENTER
	_stage.add_theme_constant_override("separation", 16)
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_stage)
	var sm := UiKit.safe_margins(get_viewport())
	# close button (top-right, absolute)
	close_button = UiKit.icon_button("close", "secondary", 96)
	close_button.name = "Close"
	close_button.position = Vector2(vs.x - 96 - 28 - sm.z, 28 + sm.y)
	close_button.pressed.connect(cancel)
	add_child(close_button)
	UiKit.pop_in(close_button, 0.1)
	var title := UiKit.title_label("GOO CAPSULE", 64)
	_stage.add_child(title)
	UiKit.pop_in(title, 0.02)
	var sub := UiKit.label("Each capsule holds a cosmetic you don't own yet!", 26, Color.WHITE, 8, Color(UiKit.C_OUTLINE, 0.7))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.custom_minimum_size = Vector2(600, 0)
	sub.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_stage.add_child(sub)
	UiKit.pop_in(sub, 0.06)
	machine = MachineScript.new()
	machine.custom_minimum_size = Vector2(380, 532)
	machine.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_stage.add_child(machine)
	UiKit.drop_in(machine, 0.08)
	_odds_box = HBoxContainer.new()
	_odds_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_odds_box.add_theme_constant_override("separation", 8)
	_odds_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_odds_box)
	UiKit.pop_in(_odds_box, 0.18)
	_info = UiKit.label("", 24, Color.WHITE, 6, Color(UiKit.C_OUTLINE, 0.6))
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stage.add_child(_info)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(row)
	token_button = UiKit.icon_text_button("capsule", "TOKEN", "grape", 34, Vector2(250, 112))
	token_button.pressed.connect(func() -> void: _try_open(true))
	row.add_child(token_button)
	open_button = UiKit.icon_text_button("coin", UiKit.fmt(Progress.capsule_price()), "gold", 40, Vector2(270, 112))
	open_button.pressed.connect(func() -> void: _try_open(false))
	row.add_child(open_button)
	UiKit.stagger_in([token_button, open_button], 0.2, 0.06)


func _refresh() -> void:
	for c in _odds_box.get_children():
		c.queue_free()
	var odds: Dictionary = Progress.capsule_odds()
	for r in GameData.RARITIES:
		if odds.has(r):
			var pct := float(odds[r])
			var txt := ("%d%%" % int(round(pct))) if pct >= 1.0 else ("%.1f%%" % pct)
			var ch := UiKit.chip("%s %s" % [str(r).to_upper(), txt], GameData.rarity_color(r), Color.WHITE, "", 19)
			_odds_box.add_child(ch)
	var tokens: int = Progress.capsule_tokens()
	var pool: Array = Progress.capsule_pool()
	token_button.visible = tokens > 0
	if token_button.has_meta("label"):
		(token_button.get_meta("label") as Label).text = "TOKEN x%d" % tokens
	open_button.disabled = pool.is_empty()
	if pool.is_empty():
		_info.text = "Collection complete! You own every cosmetic."
	else:
		_info.text = "%d cosmetics left to discover  ·  no duplicates, ever" % pool.size()


func _try_open(use_token: bool) -> void:
	if _busy:
		return
	if not Progress.can_open_capsule(use_token):
		Audio.play_sfx("error")
		Audio.haptic("fail")
		if Progress.capsule_pool().is_empty():
			Notify.toast("You already own everything!", UiKit.C_GRAPE, "trophy")
		else:
			Notify.toast("You need %s more Goo" % UiKit.fmt(Progress.capsule_price() - Save.coins), UiKit.C_CORAL, "coin")
		UiKit.shake(open_button, 12.0)
		return
	var res: Dictionary = Progress.open_capsule(use_token)
	if res.is_empty():
		return
	last_result = res
	_busy = true
	token_button.disabled = true
	open_button.disabled = true
	close_button.disabled = true
	_play_reveal(res)


# ================================================================================================ reveal

func _play_reveal(res: Dictionary) -> void:
	var vs := get_viewport().get_visible_rect().size
	var rc := GameData.rarity_color(str(res["rarity"]))
	Audio.play_sfx("capsule")
	Audio.haptic("medium")
	machine.pivot_offset = machine.size * Vector2(0.5, 1.0)
	machine.shake = 1.0
	var tw := create_tween()
	# 1) crank + rattle
	tw.tween_method(func(v: float) -> void:
		machine.knob_angle = v * TAU * 2.0
		machine.shake = sin(v * PI)
		machine.rotation = sin(v * 40.0) * 0.025 * sin(v * PI), 0.0, 1.0, 0.85).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(func() -> void:
		machine.shake = 0.0
		machine.rotation = 0.0
		machine.dispensing = true
		Audio.play_sfx("boing", 1.2)
		_spawn_ball(rc, vs))


func _spawn_ball(rc: Color, vs: Vector2) -> void:
	_ball = BallScript.new()
	_ball.setup(112.0, rc)
	add_child(_ball)
	var inv := get_global_transform().affine_inverse()
	var from: Vector2 = inv * machine.chute_global() - _ball.size * 0.5
	var land := Vector2(vs.x * 0.5, vs.y * 0.46) - _ball.size * 0.5
	_ball.position = from
	_ball.scale = Vector2(0.3, 0.3)
	var tw := _ball.create_tween()
	tw.set_parallel(true)
	tw.tween_property(_stage, "modulate:a", 0.0, 0.3)
	tw.tween_property(_ball, "scale", Vector2(1.15, 0.85), 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	# arc: up then down onto the landing point
	tw.tween_method(func(t: float) -> void:
		var p := from.lerp(land, t)
		p.y -= sin(t * PI) * 260.0
		_ball.position = p, 0.0, 1.0, 0.45).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.chain().tween_callback(func() -> void:
		Audio.haptic("light")
		Audio.play_sfx("squish", 1.1))
	tw.chain().tween_property(_ball, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	# 2) wobble x3, getting stronger, glow builds up
	for i in 3:
		var amp := 0.18 + i * 0.12
		tw.chain().tween_interval(0.12)
		tw.chain().tween_callback(func() -> void:
			Audio.play_sfx("boing", 1.0 + i * 0.18)
			Audio.haptic("light"))
		tw.chain().tween_property(_ball, "rotation", amp, 0.08).set_trans(Tween.TRANS_SINE)
		tw.parallel().tween_property(_ball, "scale", Vector2(1.08 + i * 0.04, 0.92 - i * 0.03), 0.08)
		tw.parallel().tween_property(_ball, "glow", 0.35 + i * 0.3, 0.2)
		tw.chain().tween_property(_ball, "rotation", -amp, 0.12).set_trans(Tween.TRANS_SINE)
		tw.chain().tween_property(_ball, "rotation", 0.0, 0.1).set_trans(Tween.TRANS_SINE)
		tw.parallel().tween_property(_ball, "scale", Vector2.ONE, 0.1)
	tw.chain().tween_property(_ball, "scale", Vector2(1.25, 1.25), 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(_burst)


func _burst() -> void:
	var res := last_result
	var vs := get_viewport().get_visible_rect().size
	var rc := GameData.rarity_color(str(res["rarity"]))
	Audio.play_sfx("unlock")
	Audio.haptic("success")
	var center := Vector2(vs.x * 0.5, vs.y * 0.46)
	var pal := [rc, rc.lightened(0.4), Color.WHITE, Color("ffd23f")]
	_confetti.burst(center, 110 if str(res["rarity"]) != "common" else 70, 1400.0, pal)
	_confetti.burst(Vector2(vs.x * 0.12, vs.y * 0.6), 24, 900.0, pal)
	_confetti.burst(Vector2(vs.x * 0.88, vs.y * 0.6), 24, 900.0, pal)
	_rays.color = Color(rc.lightened(0.45), 0.34)
	_rays.speed = 0.35
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_ball, "open", 1.0, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(_ball, "scale", Vector2(1.6, 1.6), 0.45)
	tw.chain().tween_callback(func() -> void:
		if is_instance_valid(_ball):
			_ball.queue_free())
	_build_reveal(res)


func _build_reveal(res: Dictionary) -> void:
	var kind := str(res["kind"])
	var id := str(res["id"])
	var it: Dictionary = GameData.get_item(kind, id)
	var rc := GameData.rarity_color(str(res["rarity"]))
	_reveal = VBoxContainer.new()
	_reveal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_reveal.alignment = BoxContainer.ALIGNMENT_CENTER
	_reveal.add_theme_constant_override("separation", 18)
	_reveal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_reveal)
	move_child(_reveal, _confetti.get_index())
	var head := UiKit.chip("NEW %s!" % GameData.KIND_NAMES.get(kind, kind).to_upper(), rc, Color.WHITE, "sparkle", 32)
	head.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_reveal.add_child(head)
	var frame := PanelContainer.new()
	var fsb := StyleBoxFlat.new()
	fsb.bg_color = rc.lightened(0.8)
	fsb.set_corner_radius_all(48)
	fsb.border_color = Color.WHITE
	fsb.set_border_width_all(8)
	fsb.shadow_color = Color(rc.darkened(0.5), 0.35)
	fsb.shadow_size = 24
	fsb.anti_aliasing_size = 1.2
	frame.add_theme_stylebox_override("panel", fsb)
	frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	frame.clip_contents = kind == "theme"
	frame.add_child(ItemPreview.make(kind, id, Vector2(440, 380), true))
	_reveal.add_child(frame)
	var nm := UiKit.title_label(str(it.get("name", id)), 60)
	_reveal.add_child(nm)
	var rr := UiKit.chip(str(res["rarity"]).to_upper() + ("  ·  LUCKY!" if bool(res.get("pity", false)) else ""), Color.WHITE, rc.darkened(0.15), "star", 28)
	rr.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_reveal.add_child(rr)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reveal.add_child(row)
	var equip := UiKit.icon_text_button("check", "EQUIP", "accent", 36, Vector2(240, 106))
	equip.pressed.connect(func() -> void:
		Save.equip(kind, id)
		Audio.play_sfx("ui_toggle", 1.15)
		_back_to_machine())
	row.add_child(equip)
	var again_txt := "AGAIN" if (Progress.can_open_capsule(false) or Progress.can_open_capsule(true)) else "AWESOME!"
	var again := UiKit.button(again_txt, "primary", 36, Vector2(240, 106))
	again.pressed.connect(_back_to_machine)
	row.add_child(again)
	UiKit.drop_in(frame, 0.05)
	UiKit.stagger_in([head, nm, rr, equip, again], 0.12, 0.07)


func _back_to_machine() -> void:
	if not is_instance_valid(_reveal):
		return
	var r := _reveal
	_reveal = null
	var tw := create_tween().set_parallel(true)
	tw.tween_property(r, "modulate:a", 0.0, 0.18)
	tw.tween_property(_stage, "modulate:a", 1.0, 0.25)
	tw.chain().tween_callback(r.queue_free)
	_rays.color = Color(1, 0.85, 0.95, 0.16)
	_rays.speed = 0.18
	machine.dispensing = false
	UiKit.drop_in(machine, 0.0)
	_busy = false
	close_button.disabled = false
	token_button.disabled = false
	open_button.disabled = false
	_refresh()


## Back / close.
func cancel() -> void:
	if _closing:
		return
	if _busy and _reveal != null:
		_back_to_machine()
		return
	if _busy:
		return
	close()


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
