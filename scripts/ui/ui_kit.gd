class_name UiKit
extends RefCounted
## Shared UI factory so every screen (incl. HUD/pause/results) looks consistent.
## Premium "candy glass" look: rounded 2-tone buttons with a chunky darker base edge, soft drop shadow,
## inner gloss highlight, squash-on-press, Fredoka semibold/bold via variable font weight.

const FONT_PATH := "res://assets/fonts/Fredoka.ttf"
const C_TEXT := Color("4a2040")       ## dark plum text on light panels
const C_LIGHT := Color("fff7fb")
const C_PINK := Color("ff6fa8")
const C_MINT := Color("3fd8b4")
const C_SKY := Color("5ab8ff")
const C_LEMON := Color("ffd23f")
const C_GRAPE := Color("9b6bff")
const C_CORAL := Color("ff7a59")
const C_MUTED := Color("9a7f93")      ## secondary text on light panels
const C_OUTLINE := Color("5a1f4a")    ## title outlines

const GlossScript := preload("res://scripts/ui/ui_gloss.gd")
const COIN_PILL_PATH := "res://scripts/ui/coin_pill.gd"

## style -> [face, edge (3D base), text, text shadow]
const STYLES := {
	"primary": [Color("ff6fa8"), Color("d9407e"), Color("ffffff"), Color("b52f68")],
	"secondary": [Color("fff7fb"), Color("e6c3d6"), Color("4a2040"), Color(1, 1, 1, 0)],
	"accent": [Color("3fd8b4"), Color("1fa587"), Color("ffffff"), Color("16876d")],
	"gold": [Color("ffd23f"), Color("e39a12"), Color("6b3a00"), Color(1, 1, 1, 0.45)],
	"danger": [Color("ff5a6a"), Color("c8324a"), Color("ffffff"), Color("a3263b")],
	"sky": [Color("5ab8ff"), Color("2f86d6"), Color("ffffff"), Color("2470b5")],
	"grape": [Color("a27bff"), Color("6f47d9"), Color("ffffff"), Color("5a37b8")],
	"coral": [Color("ff8a65"), Color("d9573a"), Color("ffffff"), Color("b8452c")],
	"ghost": [Color(1, 1, 1, 0.16), Color(1, 1, 1, 0.08), Color("ffffff"), Color(0, 0, 0, 0.15)],
}

static var _fonts := {}
static var _theme: Theme = null


## weight 400..700 (variable font).
static func font(weight: int = 600) -> Font:
	if _fonts.has(weight):
		return _fonts[weight]
	var base: Font = null
	if ResourceLoader.exists(FONT_PATH):
		base = load(FONT_PATH) as Font
	if base == null:
		var ff := FontFile.new()
		if ff.load_dynamic_font(FONT_PATH) == OK:
			base = ff
	if base == null:
		return ThemeDB.fallback_font
	var fv := FontVariation.new()
	fv.base_font = base
	var ts := TextServerManager.get_primary_interface()
	fv.variation_opentype = {ts.name_to_tag("wght"): clampi(weight, 300, 700)}
	_fonts[weight] = fv
	return fv


## Project-wide theme (applied to the root window by main.gd).
static func theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font = font(600)
	t.default_font_size = 32
	t.set_color("font_color", "Label", C_TEXT)
	# slim rounded scrollbars
	var grab := StyleBoxFlat.new()
	grab.bg_color = Color(1, 1, 1, 0.55)
	grab.set_corner_radius_all(6)
	grab.content_margin_left = 6
	grab.content_margin_right = 6
	var grab_hi := grab.duplicate() as StyleBoxFlat
	grab_hi.bg_color = Color(1, 1, 1, 0.8)
	var track := StyleBoxFlat.new()
	track.bg_color = Color(1, 1, 1, 0.12)
	track.set_corner_radius_all(6)
	track.content_margin_left = 6
	track.content_margin_right = 6
	for sb in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("grabber", sb, grab)
		t.set_stylebox("grabber_highlight", sb, grab_hi)
		t.set_stylebox("grabber_pressed", sb, grab_hi)
		t.set_stylebox("scroll", sb, track)
		t.set_stylebox("scroll_focus", sb, track)
	var empty := StyleBoxEmpty.new()
	t.set_stylebox("panel", "ScrollContainer", empty)
	t.set_stylebox("focus", "ScrollContainer", empty)
	t.set_stylebox("panel", "PanelContainer", _card_box(Color(1, 1, 1, 0.94), 40, 32))
	_theme = t
	return t


static func label(text: String, size: int = 36, color: Color = Color.WHITE, outline: int = 0, outline_color: Color = Color(0, 0, 0, 0.3)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font(700 if size >= 40 else 600))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if outline > 0:
		l.add_theme_constant_override("outline_size", outline)
		l.add_theme_color_override("font_outline_color", outline_color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Bold white title with a chunky plum outline + soft drop shadow (for headers on coloured backdrops).
static func title_label(text: String, size: int = 56) -> Label:
	var l := label(text, size, Color.WHITE, maxi(size / 5, 8), C_OUTLINE)
	l.add_theme_color_override("font_shadow_color", Color(0.25, 0.05, 0.2, 0.35))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", maxi(size / 12, 3))
	l.add_theme_constant_override("shadow_outline_size", maxi(size / 5, 8))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


static func style_colors(style: String) -> Array:
	return STYLES.get(style, STYLES["primary"])


static func _button_box(face: Color, edge: Color, radius: int, depth: int, pressed: bool, ghost: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = face
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 12
	sb.anti_aliasing = true
	sb.anti_aliasing_size = 1.2
	if ghost:
		sb.border_color = Color(1, 1, 1, 0.55)
		sb.set_border_width_all(4)
		sb.content_margin_left = 28
		sb.content_margin_right = 28
		sb.content_margin_top = 8 + (3 if pressed else 0)
		sb.content_margin_bottom = 8
		return sb
	sb.border_color = edge
	sb.border_width_bottom = (depth / 3) if pressed else depth
	sb.border_blend = false
	sb.shadow_color = Color(edge.darkened(0.55), 0.28 if not pressed else 0.18)
	sb.shadow_size = 10 if not pressed else 5
	sb.shadow_offset = Vector2(0, 8 if not pressed else 3)
	sb.content_margin_left = 28
	sb.content_margin_right = 28
	sb.content_margin_bottom = 6
	sb.content_margin_top = 6 + (depth - depth / 3 if pressed else 0)
	if pressed:
		sb.expand_margin_top = -float(depth - depth / 3)
	return sb


## Applies the candy style to any Button (used by button(), icon_button() and custom buttons).
static func style_button(b: Button, style: String = "primary", font_size: int = 40, radius: int = -1) -> void:
	var c: Array = style_colors(style)
	var face: Color = c[0]
	var edge: Color = c[1]
	var ghost := style == "ghost"
	var h := maxf(b.custom_minimum_size.y, 64.0)
	var r := radius if radius >= 0 else int(minf(h * 0.5, 44.0))
	var depth := clampi(int(h * 0.1), 6, 12)
	b.add_theme_stylebox_override("normal", _button_box(face, edge, r, depth, false, ghost))
	b.add_theme_stylebox_override("hover", _button_box(face.lightened(0.07), edge, r, depth, false, ghost))
	b.add_theme_stylebox_override("pressed", _button_box(face.darkened(0.06), edge, r, depth, true, ghost))
	b.add_theme_stylebox_override("hover_pressed", _button_box(face.darkened(0.06), edge, r, depth, true, ghost))
	var dis := _button_box(Color("e7dde3"), Color("c3b3bd"), r, depth, false, ghost)
	dis.shadow_color = Color(0, 0, 0, 0.08)
	b.add_theme_stylebox_override("disabled", dis)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var tc: Color = c[2]
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(k, tc)
	b.add_theme_color_override("font_disabled_color", Color("a8949f"))
	b.add_theme_color_override("icon_normal_color", tc)
	b.add_theme_font_override("font", font(700))
	b.add_theme_font_size_override("font_size", font_size)
	var sh: Color = c[3]
	if sh.a > 0.0:
		b.add_theme_color_override("font_shadow_color", sh)
		b.add_theme_constant_override("shadow_offset_x", 0)
		b.add_theme_constant_override("shadow_offset_y", maxi(font_size / 14, 2))
	b.set_meta("ui_style", style)
	b.set_meta("ui_depth", depth)
	if not ghost and not b.has_node("Gloss"):
		var g: Control = GlossScript.new()
		g.name = "Gloss"
		g.radius = r
		g.depth = depth
		b.add_child(g)
	_attach_feedback(b)


## Squash-on-press + haptic (+ optional click sound; "" = silent) for custom buttons such as cards.
static func add_press_feedback(b: BaseButton, sfx: String = "ui_click") -> void:
	b.set_meta("ui_sfx", sfx)
	_attach_feedback(b)


static func _attach_feedback(b: BaseButton) -> void:
	if b.has_meta("ui_feedback"):
		return
	b.set_meta("ui_feedback", true)
	b.focus_mode = Control.FOCUS_NONE
	b.resized.connect(func() -> void: b.pivot_offset = b.size * 0.5)
	b.button_down.connect(func() -> void: _squash(b, true))
	b.button_up.connect(func() -> void: _squash(b, false))
	b.pressed.connect(func() -> void: click_feedback(b))


static func click_feedback(b: Node = null) -> void:
	var sfx := "ui_click"
	if b != null and b.has_meta("ui_sfx"):
		sfx = str(b.get_meta("ui_sfx"))
	var ml := Engine.get_main_loop() as SceneTree
	if ml == null:
		return
	var audio := ml.root.get_node_or_null("Audio")
	if audio != null:
		if sfx != "":
			audio.play_sfx(sfx)
		audio.haptic("light")


static func _squash(b: Control, down: bool) -> void:
	if not b.is_inside_tree():
		return
	b.pivot_offset = b.size * 0.5
	if b.has_meta("ui_tween"):
		var old: Tween = b.get_meta("ui_tween")
		if old != null and old.is_valid():
			old.kill()
	var tw := b.create_tween()
	b.set_meta("ui_tween", tw)
	if down:
		tw.tween_property(b, "scale", Vector2(1.06, 0.9), 0.06).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	else:
		# overshoot: stretch tall, then settle with a springy wobble
		tw.tween_property(b, "scale", Vector2(0.94, 1.08), 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(b, "scale", Vector2(1.03, 0.98), 0.08).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tw.tween_property(b, "scale", Vector2.ONE, 0.32).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


## style: "primary" (pink), "secondary" (white), "accent" (mint), "gold", "danger", "ghost" (+ "sky", "grape", "coral").
## Buttons squash on press, play Audio "ui_click" and a light haptic.
static func button(text: String, style: String = "primary", font_size: int = 40, min_size: Vector2 = Vector2(0, 96)) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	style_button(b, style, font_size)
	return b


## Button with a vector icon left of the text.
static func icon_text_button(icon_name: String, text: String, style: String = "primary", font_size: int = 40, min_size: Vector2 = Vector2(0, 96)) -> Button:
	var b := button("", style, font_size, min_size)
	var c: Array = style_colors(style)
	var depth: int = b.get_meta("ui_depth", 8)
	var hb := HBoxContainer.new()
	hb.name = "Content"
	hb.set_anchors_preset(Control.PRESET_FULL_RECT)
	hb.offset_bottom = -depth
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", int(font_size * 0.3))
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ic := UiIcon.make(icon_name, font_size * 1.1, c[2])
	ic.shadow = c[3].a > 0.0
	ic.shadow_color = Color(c[3], 0.55)
	hb.add_child(ic)
	var l := label(text, font_size, c[2])
	l.add_theme_font_override("font", font(700))
	var sh: Color = c[3]
	if sh.a > 0.0:
		l.add_theme_color_override("font_shadow_color", sh)
		l.add_theme_constant_override("shadow_offset_y", maxi(font_size / 14, 2))
	hb.add_child(l)
	b.add_child(hb)
	b.set_meta("content", hb)
	b.set_meta("label", l)
	b.set_meta("icon", ic)
	# shift content with the pressed face
	b.button_down.connect(func() -> void: hb.position.y = depth * 0.6)
	b.button_up.connect(func() -> void: hb.position.y = 0)
	var w := ic.custom_minimum_size.x + l.get_minimum_size().x + font_size * 0.3 + 64
	b.custom_minimum_size.x = maxf(min_size.x, w)
	return b


## Round button showing a UiIcon.
static func icon_button(icon_name: String, style: String = "secondary", size: float = 96.0) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(size, size)
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	style_button(b, style, 32, int(size * 0.5))
	var c: Array = style_colors(style)
	var depth: int = b.get_meta("ui_depth", 8)
	var ic := UiIcon.make(icon_name, size * 0.5, c[2] if style != "secondary" else C_PINK)
	ic.set_anchors_preset(Control.PRESET_FULL_RECT)
	var pad := size * 0.25
	ic.offset_left = pad
	ic.offset_right = -pad
	ic.offset_top = pad - depth * 0.5
	ic.offset_bottom = -pad - depth * 0.5
	ic.shadow = style != "secondary" and style != "ghost"
	ic.shadow_color = Color(c[3], 0.6)
	b.add_child(ic)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.set_meta("icon", ic)
	b.button_down.connect(func() -> void:
		ic.offset_top = pad + depth * 0.1
		ic.offset_bottom = -pad + depth * 0.1)
	b.button_up.connect(func() -> void:
		ic.offset_top = pad - depth * 0.5
		ic.offset_bottom = -pad - depth * 0.5)
	b.set_meta("ui_sfx", "ui_back" if icon_name == "back" or icon_name == "close" else "ui_click")
	return b


static func _card_box(bg: Color, radius: int, padding: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 12
	sb.anti_aliasing_size = 1.2
	sb.border_color = Color(bg.darkened(0.1), minf(bg.a + 0.05, 1.0)) if bg.v > 0.6 else bg.darkened(0.25)
	sb.border_width_bottom = 8
	sb.shadow_color = Color(0.35, 0.08, 0.28, 0.16)
	sb.shadow_size = 14
	sb.shadow_offset = Vector2(0, 10)
	sb.set_content_margin_all(padding)
	sb.content_margin_bottom = padding + 8
	return sb


static func panel(bg: Color = Color(1, 1, 1, 0.94), radius: int = 40, padding: int = 32) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _card_box(bg, radius, padding))
	return p


## Header row: back button + title. on_back defaults to Router.back().
static func header(title: String, on_back: Callable = Callable()) -> Control:
	var hb := HBoxContainer.new()
	hb.custom_minimum_size = Vector2(0, 110)
	hb.add_theme_constant_override("separation", 16)
	var back := icon_button("back", "secondary", 96)
	back.name = "Back"
	if on_back.is_valid():
		back.pressed.connect(on_back)
	else:
		back.pressed.connect(func() -> void:
			var ml := Engine.get_main_loop() as SceneTree
			var r := ml.root.get_node_or_null("Router") if ml != null else null
			if r != null:
				r.back())
	back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(back)
	var t := title_label(title, 54)
	t.name = "Title"
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(t)
	var right := Control.new()
	right.name = "Right"
	right.custom_minimum_size = Vector2(96, 96)
	right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(right)
	return hb


## Header with the coin pill on the right.
static func header_with_coins(title: String, on_back: Callable = Callable()) -> Control:
	var h := header(title, on_back)
	var right: Control = h.get_node("Right")
	h.remove_child(right)
	right.free()
	var t: Label = h.get_node("Title")
	t.add_theme_font_size_override("font_size", 46 if title.length() > 8 else 52)
	t.add_theme_constant_override("outline_size", 10)
	t.add_theme_constant_override("shadow_outline_size", 10)
	var pill := coin_pill()
	pill.name = "Right"
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(pill)
	return h


## Coin counter pill that live-updates from Save.coins_changed.
static func coin_pill() -> Control:
	return (load(COIN_PILL_PATH) as GDScript).new()


## Elastic entrance animation (scale from 0.6 + fade) after delay.
static func pop_in(node: CanvasItem, delay: float = 0.0) -> void:
	if node == null:
		return
	node.modulate.a = 0.0
	var ctl := node as Control
	if ctl != null:
		ctl.scale = Vector2(0.6, 0.6)
	elif node is Node2D:
		(node as Node2D).scale = Vector2(0.6, 0.6)
	var tw := node.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
	tw.tween_callback(func() -> void:
		if ctl != null:
			ctl.pivot_offset = ctl.size * 0.5)
	tw.set_parallel(true)
	tw.tween_property(node, "modulate:a", 1.0, 0.18)
	tw.tween_property(node, "scale", Vector2.ONE, 0.55).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


## Margins (left, top, right, bottom) of the display safe area in viewport (canvas) units.
static func safe_margins(vp: Viewport) -> Vector4:
	if vp == null:
		return Vector4.ZERO
	var vis := vp.get_visible_rect().size
	if DisplayServer.get_name() == "headless":
		return Vector4.ZERO
	var win := Vector2(DisplayServer.window_get_size())
	var safe := DisplayServer.get_display_safe_area()
	if win.x <= 0.0 or win.y <= 0.0 or safe.size.x <= 0:
		return Vector4.ZERO
	var scr := Vector2(DisplayServer.screen_get_size())
	if (scr - win).length() > 4.0:
		return Vector4.ZERO   # windowed (desktop): no notch insets
	var k := vis / win
	return Vector4(safe.position.x * k.x, safe.position.y * k.y,
		maxf(win.x - safe.end.x, 0.0) * k.x, maxf(win.y - safe.end.y, 0.0) * k.y)


## Small rounded "chip" with optional icon (rarity tags, modifiers...).
static func chip(text: String, bg: Color, fg: Color = Color.WHITE, icon_name: String = "", font_size: int = 24) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(100)
	sb.content_margin_left = font_size * 0.7
	sb.content_margin_right = font_size * 0.7
	sb.content_margin_top = font_size * 0.15
	sb.content_margin_bottom = font_size * 0.2
	sb.anti_aliasing_size = 1.2
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", int(font_size * 0.3))
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(hb)
	if icon_name != "":
		hb.add_child(UiIcon.make(icon_name, font_size * 1.05, fg))
	var l := label(text, font_size, fg)
	l.add_theme_font_override("font", font(700))
	hb.add_child(l)
	p.set_meta("label", l)
	return p


## Price tag: coin icon + amount.
static func price_tag(amount: int, font_size: int = 28, color: Color = C_TEXT) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(UiIcon.make("coin", font_size * 1.1))
	var l := label(fmt(amount), font_size, color)
	l.add_theme_font_override("font", font(700))
	hb.add_child(l)
	return hb


## 12345 -> "12,345"
static func fmt(n: int) -> String:
	var neg := n < 0
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if neg else "") + s + out


## Horizontal shake (error feedback).
static func shake(node: Control, strength: float = 14.0) -> void:
	if node == null or not node.is_inside_tree():
		return
	var tw := node.create_tween()
	var p0 := node.position.x
	for i in 6:
		var off := strength * (1.0 - i / 6.0) * (1.0 if i % 2 == 0 else -1.0)
		tw.tween_property(node, "position:x", p0 + off, 0.04)
	tw.tween_property(node, "position:x", p0, 0.04)



## Staggered elastic entrance for a list of nodes (cascade).
static func stagger_in(nodes: Array, delay: float = 0.0, step: float = 0.05) -> void:
	var i := 0
	for n in nodes:
		if n is CanvasItem:
			pop_in(n, delay + i * step)
			i += 1


## Bouncy "drop in" entrance: starts squashed above its slot, lands with a jelly wobble (scale only, so it is
## safe inside containers).
static func drop_in(node: Control, delay: float = 0.0) -> void:
	if node == null:
		return
	node.modulate.a = 0.0
	node.scale = Vector2(0.7, 1.35)
	var tw := node.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
	tw.tween_callback(func() -> void: node.pivot_offset = Vector2(node.size.x * 0.5, node.size.y))
	tw.tween_property(node, "modulate:a", 1.0, 0.12)
	tw.tween_property(node, "scale", Vector2(1.18, 0.82), 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(node, "scale", Vector2.ONE, 0.6).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


## Number tick-up on a Label ("1,234"); fmt_cb(int) -> String optional. Returns the tween.
static func tick_label(l: Label, from: int, to: int, duration: float = 0.8, fmt_cb: Callable = Callable(), delay: float = 0.0) -> Tween:
	var f := fmt_cb if fmt_cb.is_valid() else func(v: int) -> String: return fmt(v)
	l.text = f.call(from)
	var tw := l.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
	tw.tween_method(func(v: float) -> void: l.text = f.call(int(round(v))), float(from), float(to), duration) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	l.pivot_offset = l.size * 0.5
	tw.tween_property(l, "scale", Vector2(1.18, 1.18), 0.08)
	tw.tween_property(l, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	return tw


## Reward fly-in: `count` small icons burst from `from` (global) and swoop to `to` (global) on `parent`.
## on_arrive is called once per icon (e.g. to bump a counter). Cheap: <= 10 UiIcon nodes, freed on arrival.
static func fly_icons(parent: Node, icon_name: String, from: Vector2, to: Vector2, count: int = 6,
		on_arrive: Callable = Callable(), size: float = 44.0, delay: float = 0.0) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var layer := Control.new()
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.z_index = 80
	parent.add_child(layer)
	# work in the layer's local space (no top_level: it would drop the parent's z order)
	var inv := layer.get_global_transform().affine_inverse()
	from = inv * from
	to = inv * to
	var n := clampi(count, 1, 10)
	var left := [n]
	for i in n:
		var ic := make_icon(icon_name, size)
		ic.position = from - Vector2(size, size) * 0.5
		ic.scale = Vector2.ZERO
		ic.pivot_offset = Vector2(size, size) * 0.5
		layer.add_child(ic)
		var ang := -PI * 0.5 + randf_range(-1.3, 1.3)
		var mid := from + Vector2(cos(ang), sin(ang)) * randf_range(70.0, 150.0)
		var t0 := delay + i * 0.06
		var tw := ic.create_tween()
		tw.tween_interval(t0)
		tw.set_parallel(true)
		tw.tween_property(ic, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(ic, "position", mid - Vector2(size, size) * 0.5, 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.chain().tween_property(ic, "position", to - Vector2(size, size) * 0.5, 0.42).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		tw.parallel().tween_property(ic, "scale", Vector2(0.6, 0.6), 0.42)
		tw.chain().tween_callback(func() -> void:
			ic.queue_free()
			if on_arrive.is_valid():
				on_arrive.call()
			left[0] -= 1
			if left[0] <= 0 and is_instance_valid(layer):
				layer.queue_free())


static func make_icon(icon_name: String, size: float) -> Control:
	var ic := UiIcon.make(icon_name, size, Color.WHITE if icon_name == "coin" else C_PINK)
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return ic
