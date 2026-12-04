extends Node
## Autoload "Save" — STUB (owner: meta agent). Local persistence in user://squish_save.json (atomic write, versioned).

signal coins_changed(coins: int)
signal equipped_changed(kind: String, id: String)
signal settings_changed(key: String, value: Variant)

var data: Dictionary = {}
var coins: int = 0
var best_score: int = 0
## Settings keys: music_volume (0..1, 0.8), sfx_volume (0..1, 0.9), vibration (true), screen_shake (true),
## sensitivity (0.6..1.6, 1.0), left_handed (false), show_fps (false)


func get_setting(_key: String, default_value: Variant = null) -> Variant:
	return default_value


func set_setting(key: String, value: Variant) -> void:
	settings_changed.emit(key, value)


func add_coins(n: int) -> void:
	coins += n
	coins_changed.emit(coins)


func spend_coins(n: int) -> bool:
	if coins < n:
		return false
	coins -= n
	coins_changed.emit(coins)
	return true


func is_owned(_kind: String, _id: String) -> bool:
	return true


func own(_kind: String, _id: String) -> void:
	pass


func equipped(kind: String) -> String:
	return GameData.DEFAULTS.get(kind, "")


func equip(kind: String, id: String) -> void:
	equipped_changed.emit(kind, id)


## Generic flags (tutorial seen etc.)
func get_flag(_name: String) -> bool:
	return false


func set_flag(_name: String, _value: bool = true) -> void:
	pass


func flush() -> void:
	pass


func reset_all() -> void:
	pass
