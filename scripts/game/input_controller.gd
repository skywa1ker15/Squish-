extends Node
## Gameplay input for the game screen: relative multi-touch drag, pinch-to-squeeze, double-tap split,
## HUD buttons tracked per touch index (so SQUEEZE can be held while another finger drags) and a desktop
## keyboard fallback. Touches that START on a HUD button never drive the blob.
##
## The game polls consume() once per physics frame:
##   {"main": Vector2, "left": Vector2, "right": Vector2, "dual": bool, "active": bool,
##    "master_right": bool, "began": bool}
##   main  = combined relative delta (single finger / pinch midpoint / keyboard), already scaled
##   left/right = per-side deltas while two fingers drive split halves independently ("dual")
##   active = a finger or movement key is currently driving
##   master_right = the single driving finger started on the right half (mirror master = right blob)
##   began = driving (re)started since the last consume -> re-anchor targets on the blobs
## Bot/test API: inject_touch(), inject_drag(), inject_split(), set_bot_squeeze(), inject_pause().

signal first_input                    ## very first gameplay touch / key
signal split_requested                ## SPLIT button, double-tap or Space
signal pause_requested
signal squeeze_changed(on: bool)

const TAP_TIME := 0.24                ## max press duration for a tap (s)
const TAP_MOVE := 28.0                ## max travel for a tap (px)
const DOUBLE_TAP_GAP := 0.32          ## max time between tap release and next press
const DOUBLE_TAP_DIST := 150.0
const PINCH_IN := 0.78                ## distance ratio that starts a pinch squeeze
const PINCH_OUT := 0.9                ## ratio that ends it
const KEY_SPEED := 760.0              ## px/s of keyboard movement (x sensitivity)

var hud: Object = null                ## must implement button_at(pos) -> String and set_button_held(id, on)
var enabled := true                   ## gameplay input accepted
var split_mode := false               ## set by the game each frame (two fingers => independent halves)
var view_width := Tuning.VIEW_W
var sensitivity := 1.0

var squeeze_on := false               ## combined squeeze state (button / pinch / key / bot)

var _fingers := {}                    ## index -> {start, pos, t0, travel, button, order}
var _order := 0
var _acc_main := Vector2.ZERO
var _acc_left := Vector2.ZERO
var _acc_right := Vector2.ZERO
var _began := false
var _started := false
var _time := 0.0
var _last_tap_t := -10.0
var _last_tap_pos := Vector2.ZERO
var _pinch := false
var _pinch_d0 := 0.0
var _key_squeeze := false
var _bot_squeeze := false
var _keys_active := false


func _ready() -> void:
	sensitivity = float(Save.get_setting("sensitivity", 1.0))
	if not Save.settings_changed.is_connected(_on_setting):
		Save.settings_changed.connect(_on_setting)


func _on_setting(key: String, value: Variant) -> void:
	if key == "sensitivity":
		sensitivity = float(value)


func _process(delta: float) -> void:
	var ts := maxf(Engine.time_scale, 0.01)
	_time += delta / ts


## Clears every held state (pause / death / respawn).
func reset() -> void:
	for idx in _fingers:
		var f: Dictionary = _fingers[idx]
		if f.button != "" and hud != null:
			hud.set_button_held(f.button, false)
	_fingers.clear()
	_acc_main = Vector2.ZERO
	_acc_left = Vector2.ZERO
	_acc_right = Vector2.ZERO
	_pinch = false
	_key_squeeze = false
	_bot_squeeze = false
	_update_squeeze()


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		_on_touch(st.index, st.pressed, st.position)
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		_on_drag(sd.index, sd.position)
	elif event is InputEventKey:
		_on_key(event as InputEventKey)


# ------------------------------------------------------------------ bot / test API

func inject_touch(index: int, pressed: bool, pos: Vector2) -> void:
	_on_touch(index, pressed, pos)


func inject_drag(index: int, pos: Vector2) -> void:
	_on_drag(index, pos)


func inject_split() -> void:
	if enabled:
		_mark_started()
		split_requested.emit()


func inject_pause() -> void:
	pause_requested.emit()


func set_bot_squeeze(on: bool) -> void:
	_bot_squeeze = on
	_update_squeeze()


# ------------------------------------------------------------------ handlers

func _on_touch(index: int, pressed: bool, pos: Vector2) -> void:
	if pressed:
		if _fingers.has(index):
			_release_finger(index, pos)
		var btn := ""
		if hud != null:
			btn = str(hud.button_at(pos))
		_order += 1
		var f := {"start": pos, "pos": pos, "t0": _time, "travel": 0.0, "button": btn, "order": _order}
		_fingers[index] = f
		if btn != "":
			_press_button(btn)
			return
		if not enabled:
			return
		_mark_started()
		_began = true
		# double tap => split toggle
		if _time - _last_tap_t < DOUBLE_TAP_GAP and pos.distance_to(_last_tap_pos) < DOUBLE_TAP_DIST:
			_last_tap_t = -10.0
			split_requested.emit()
		var drags := _drag_fingers()
		if drags.size() == 2:
			_pinch_d0 = (drags[0].pos as Vector2).distance_to(drags[1].pos)
			_pinch = false
	else:
		_release_finger(index, pos)


func _release_finger(index: int, pos: Vector2) -> void:
	if not _fingers.has(index):
		return
	var f: Dictionary = _fingers[index]
	_fingers.erase(index)
	if f.button != "":
		if hud != null:
			hud.set_button_held(f.button, false)
		if f.button == "squeeze":
			_update_squeeze()
		return
	if enabled and _time - float(f.t0) < TAP_TIME and float(f.travel) < TAP_MOVE:
		_last_tap_t = _time
		_last_tap_pos = pos
	if _pinch and _drag_fingers().size() < 2:
		_pinch = false
		_update_squeeze()
	# remaining finger takes over: re-anchor
	if not _drag_fingers().is_empty():
		_began = true


func _on_drag(index: int, pos: Vector2) -> void:
	if not _fingers.has(index):
		# drag without a press (e.g. focus regained mid-touch): adopt it as a new finger
		_on_touch(index, true, pos)
		return
	var f: Dictionary = _fingers[index]
	var d: Vector2 = pos - f.pos
	f.pos = pos
	f.travel = float(f.travel) + d.length()
	if f.button != "" or not enabled:
		return
	var k := sensitivity * Tuning.DRAG_GAIN
	var drags := _drag_fingers()
	if drags.size() >= 2:
		# dual: each of the two oldest fingers drives its side
		var a: Dictionary = drags[0]
		var b: Dictionary = drags[1]
		var left: Dictionary = a if (a.start as Vector2).x <= (b.start as Vector2).x else b
		if split_mode:
			if is_same(f, left):
				_acc_left += d * k
			elif is_same(f, a) or is_same(f, b):
				_acc_right += d * k
		else:
			# pinch / two-finger move: midpoint moves the blob
			if is_same(f, a) or is_same(f, b):
				_acc_main += d * k * 0.5
			var dist := (a.pos as Vector2).distance_to(b.pos)
			if not _pinch:
				_pinch_d0 = maxf(_pinch_d0, dist)
				if _pinch_d0 > 70.0 and dist < _pinch_d0 * PINCH_IN:
					_pinch = true
					_update_squeeze()
			elif dist > _pinch_d0 * PINCH_OUT:
				_pinch = false
				_pinch_d0 = dist
				_update_squeeze()
	else:
		_acc_main += d * k


func _on_key(e: InputEventKey) -> void:
	if e.echo:
		return
	var key := e.physical_keycode if e.physical_keycode != 0 else e.keycode
	match key:
		KEY_SHIFT:
			_key_squeeze = e.pressed
			if e.pressed and enabled:
				_mark_started()
			_update_squeeze()
		KEY_SPACE:
			if e.pressed and enabled:
				_mark_started()
				split_requested.emit()
		KEY_ESCAPE, KEY_P:
			if e.pressed:
				if is_inside_tree():
					get_viewport().set_input_as_handled()
				pause_requested.emit()


func _press_button(btn: String) -> void:
	if hud != null:
		hud.set_button_held(btn, true)
	match btn:
		"pause":
			pause_requested.emit()
		"split":
			if enabled:
				_mark_started()
				split_requested.emit()
		"squeeze":
			if enabled:
				_mark_started()
			_update_squeeze()


func _mark_started() -> void:
	if not _started:
		_started = true
		first_input.emit()


func _drag_fingers() -> Array:
	var out: Array = []
	for idx in _fingers:
		var f: Dictionary = _fingers[idx]
		if f.button == "":
			out.append(f)
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x.order) < int(y.order))
	return out


func _button_held(btn: String) -> bool:
	for idx in _fingers:
		if (_fingers[idx] as Dictionary).button == btn:
			return true
	return false


func _update_squeeze() -> void:
	var on := enabled and (_button_held("squeeze") or _pinch or _key_squeeze or _bot_squeeze)
	if on != squeeze_on:
		squeeze_on = on
		squeeze_changed.emit(on)


## Keyboard movement vector (-1..1) from arrows / WASD.
func _key_dir() -> Vector2:
	var v := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_LEFT) or Input.is_physical_key_pressed(KEY_A):
		v.x -= 1.0
	if Input.is_physical_key_pressed(KEY_RIGHT) or Input.is_physical_key_pressed(KEY_D):
		v.x += 1.0
	if Input.is_physical_key_pressed(KEY_UP) or Input.is_physical_key_pressed(KEY_W):
		v.y -= 1.0
	if Input.is_physical_key_pressed(KEY_DOWN) or Input.is_physical_key_pressed(KEY_S):
		v.y += 1.0
	return v.limit_length(1.0)


## Called once per physics frame by the game (dt = game delta).
func consume(dt: float) -> Dictionary:
	var drags := _drag_fingers() if enabled else []
	var kd := _key_dir() if enabled else Vector2.ZERO
	var keys := kd != Vector2.ZERO
	if keys:
		_mark_started()
		if not _keys_active:
			_began = true
		_acc_main += kd * KEY_SPEED * sensitivity * dt
	_keys_active = keys
	var master_right := false
	if drags.size() == 1:
		master_right = (drags[0].start as Vector2).x > view_width * 0.5
	var out := {
		"main": _acc_main, "left": _acc_left, "right": _acc_right,
		"dual": split_mode and drags.size() >= 2, "active": enabled and (not drags.is_empty() or keys),
		"master_right": master_right, "began": _began,
	}
	_acc_main = Vector2.ZERO
	_acc_left = Vector2.ZERO
	_acc_right = Vector2.ZERO
	_began = false
	return out


func touching() -> bool:
	return not _drag_fingers().is_empty()
