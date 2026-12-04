extends Node
## Autoload "Audio" — STUB (owner: audio agent). Buses Master/Music/SFX, pooled SFX voices, crossfaded music,
## pause low-pass, and haptics (Input.vibrate_handheld) honouring Save settings.
## SFX names: squish, stretch, bounce, boing, wall, collect, collect_rare, collect_multi, collect_heart, combo,
##   combo_big, split, merge, squeeze, unsqueeze, hit, death, game_over, milestone, new_best, warning, whoosh,
##   safe_zone, spawn, ui_click, ui_back, ui_toggle, purchase, unlock, error, reward, countdown, go
## Music tracks: menu, candy, bubble, neon, ocean, galaxy, jungle, crystal, sunset, aurora, lava


func play_sfx(_sfx: String, _pitch: float = 1.0, _volume_db: float = 0.0, _jitter: float = 0.04) -> void:
	pass


func play_music(_track: String, _fade: float = 0.8) -> void:
	pass


func stop_music(_fade: float = 0.6) -> void:
	pass


## Re-read volumes from Save settings.
func apply_settings() -> void:
	pass


func set_paused_filter(_on: bool) -> void:
	pass


## 0..1 run intensity (subtle filter/volume lift as difficulty rises).
func set_intensity(_v: float) -> void:
	pass


## kind: light | medium | heavy | success | fail | tick
func haptic(_kind: String) -> void:
	pass
