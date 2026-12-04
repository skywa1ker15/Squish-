class_name UiKit
extends RefCounted
## STUB (owner: meta agent). Shared UI factory so every screen (incl. HUD/pause/results) looks consistent.

const FONT_PATH := "res://assets/fonts/Fredoka.ttf"
const C_TEXT := Color("4a2040")       ## dark plum text on light panels
const C_LIGHT := Color("fff7fb")
const C_PINK := Color("ff6fa8")
const C_MINT := Color("3fd8b4")
const C_SKY := Color("5ab8ff")
const C_LEMON := Color("ffd23f")
const C_GRAPE := Color("9b6bff")
const C_CORAL := Color("ff7a59")


## weight 400..700 (variable font).
static func font(_weight: int = 600) -> Font:
	return ThemeDB.fallback_font


static func label(text: String, _size: int = 36, _color: Color = Color.WHITE, _outline: int = 0, _outline_color: Color = Color(0, 0, 0, 0.3)) -> Label:
	var l := Label.new()
	l.text = text
	return l


## style: "primary" (pink), "secondary" (white), "accent" (mint), "gold", "danger", "ghost".
## Buttons squash on press, play Audio "ui_click" and a light haptic.
static func button(text: String, _style: String = "primary", _font_size: int = 40, _min_size: Vector2 = Vector2(0, 96)) -> Button:
	var b := Button.new()
	b.text = text
	return b


## Round button showing a UiIcon.
static func icon_button(_icon: String, _style: String = "secondary", _size: float = 96.0) -> Button:
	return Button.new()


static func panel(_bg: Color = Color(1, 1, 1, 0.94), _radius: int = 40, _padding: int = 32) -> PanelContainer:
	return PanelContainer.new()


## Header row: back button + title. on_back defaults to Router.back().
static func header(_title: String, _on_back: Callable = Callable()) -> Control:
	return HBoxContainer.new()


## Coin counter pill that live-updates from Save.coins_changed.
static func coin_pill() -> Control:
	return HBoxContainer.new()


## Elastic entrance animation (scale from 0.6 + fade) after delay.
static func pop_in(_node: CanvasItem, _delay: float = 0.0) -> void:
	pass
