class_name UiIcon
extends Control
## STUB (owner: meta agent). Vector icons drawn with _draw (no image assets). Icons:
## pause, play, back, home, restart, settings, star, coin, heart, lock, check, music, sound, vibrate, trophy,
## calendar, palette, shirt, chart, split, squeeze, gift, close, drop, eye, sparkle, flag, target, clock, bolt

var icon := "star"
var color := Color.WHITE


static func make(p_icon: String, size: float = 48.0, p_color: Color = Color.WHITE) -> UiIcon:
	var i := UiIcon.new()
	i.icon = p_icon
	i.color = p_color
	i.custom_minimum_size = Vector2(size, size)
	return i
