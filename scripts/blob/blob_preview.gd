class_name BlobPreview
extends Control
## Live, wobbling blob for menus / collection cards.
## mode "idle": blob sits centred on an invisible floor, breathes, hops occasionally, looks around, jiggles
##   when tapped (squish sound) and dozes off (sleepy face) after a while without interaction.
## mode "orbit": small blob loops around the rect showing its trail (trail previews).
## The Blob child lives in this control's local coordinates. Cheap enough for ~20 on one screen:
## 16-point body, 2 substeps, and simulation sleeps while the control is hidden or scrolled off-screen.

const BlobScript := preload("res://scripts/blob/blob.gd")
const TrailScript := preload("res://scripts/blob/blob_trail.gd")

signal tapped

var skin_id := "classic"
var eye_id := "classic"
var trail_id := ""
var mode := "idle"
var blob_scale := 1.0      ## 1.0 = radius fits ~38% of min(rect width, height)
var interactive := true
var can_sleep := true      ## idle mode: fall asleep after SLEEP_AFTER seconds without taps

const SLEEP_AFTER := 16.0

## v1.2 accessory hook: hat shown on this preview ("" = equipped hat, "none" = bare head). headroom (0..0.4)
## lowers and shrinks the blob a little so tall hats stay inside the rect.
var hat_id := ""
var headroom := 0.0

var blob: Blob
var trail: BlobTrail
var _cw := CollisionWorld.new()
var _rng := RandomNumberGenerator.new()
var _t := 0.0
var _home := Vector2.ZERO
var _r := 40.0
var _hop_cd := 2.5
var _hop_phase := -1.0
var _look_cd := 1.0
var _idle := 0.0
var _asleep := false
var _built_size := Vector2.ZERO
var _built_key := ""
var _awake_sim := true


func _ready() -> void:
	_rng.randomize()
	_t = _rng.randf() * 10.0
	_hop_cd = _rng.randf_range(1.5, 4.0)
	mouse_filter = Control.MOUSE_FILTER_PASS if interactive else Control.MOUSE_FILTER_IGNORE
	resized.connect(_on_resized)
	_build(false)


func configure(p_skin: String, p_eyes: String, p_trail: String = "", p_mode: String = "idle") -> void:
	skin_id = p_skin
	eye_id = p_eyes
	trail_id = p_trail
	mode = p_mode
	if is_inside_tree():
		mouse_filter = Control.MOUSE_FILTER_PASS if interactive else Control.MOUSE_FILTER_IGNORE
		_build(true)


func jiggle(strength: float = 1.0) -> void:
	if blob == null:
		return
	blob.gulp(strength * 1.2)
	blob.apply_impulse(Vector2(0, -_r * 4.0 * strength))
	_wake()
	blob.set_expression("happy", 0.8)


func _preview_size() -> Vector2:
	var sz := size
	if sz.x < 8.0 or sz.y < 8.0:
		sz = custom_minimum_size
	if sz.x < 8.0 or sz.y < 8.0:
		sz = Vector2(200, 200)
	return sz


func _on_resized() -> void:
	if (_preview_size() - _built_size).length() > 2.0:
		_build(false)


func _build(pop: bool) -> void:
	var sz := _preview_size()
	_built_size = sz
	var key := "%s|%s|%s|%s|%.2f|%s" % [skin_id, eye_id, trail_id, mode, blob_scale, hat_id]
	if blob == null:
		blob = BlobScript.new()
		blob.point_count = 14
		blob.subdiv = 4
		blob.substeps = 2
		blob.top_margin_frac = 0.0
		add_child(blob)
	var m := minf(sz.x, sz.y)
	if mode == "orbit":
		_r = maxf(m * 0.15 * blob_scale, 8.0)
		_home = sz * 0.5
		_cw.bounds = Rect2(Vector2(-400, -400), sz + Vector2(800, 800))
		_cw.clear()
		blob.floor_y = INF
		blob.draw_shadow = false
	else:
		_r = maxf(m * 0.38 * blob_scale * (1.0 - headroom * 0.5), 8.0)
		# rest the body slightly below centre so the face sits in the middle of the card
		_home = Vector2(sz.x * 0.5, sz.y * 0.5 + _r * (0.08 + headroom * 1.2))
		_cw.bounds = Rect2(Vector2(-_r, -_r * 3.0), sz + Vector2(2.0 * _r, _r * 3.0))
		_cw.clear()
		blob.floor_y = _home.y + _r * 0.89 + 1.0
		blob.draw_shadow = true
	blob.init_blob(_home, _r, skin_id, eye_id)
	var face = blob.get_node_or_null("Face")
	if face != null and "hat_override" in face:
		face.hat_override = hat_id
	if pop or key != _built_key and _built_key != "":
		blob.play_spawn()
	_built_key = key
	blob.set_target(_home + Vector2(0, _r * 0.05))
	clip_contents = mode == "orbit"
	if mode == "orbit":
		if trail == null:
			trail = TrailScript.new()
			add_child(trail)
			move_child(trail, 0)
		trail.setup(trail_id if trail_id != "" else "goo", blob.get_base_color())
		trail.drift = Vector2(0, _r * 5.0)
		trail.intensity = 0.9
		trail.visible = true
	elif trail != null:
		trail.clear()
		trail.visible = false
	_asleep = false
	_idle = 0.0


func _on_screen() -> bool:
	if not is_visible_in_tree():
		return false
	var vp := get_viewport()
	if vp == null:
		return false
	var vr := Rect2(Vector2.ZERO, vp.get_visible_rect().size)
	return get_global_rect().grow(_r).intersects(vr)


func _process(delta: float) -> void:
	if blob == null:
		return
	var on := _on_screen()
	if on != _awake_sim:
		_awake_sim = on
		blob.set_process(on)
		if trail != null:
			trail.set_process(on)
	if not on:
		return
	delta = minf(delta, 1.0 / 20.0)
	_t += delta
	if mode == "orbit":
		_orbit(delta)
	else:
		_idle_mode(delta)
	blob.step(delta, _cw)
	if trail != null and trail.visible:
		trail.feed(blob.center, blob.radius, blob.velocity, delta, 0)


func _orbit(_delta: float) -> void:
	var sz := _built_size
	var a := _t * 2.2
	var p := Vector2(sz.x * 0.5, sz.y * 0.4) + Vector2(cos(a) * sz.x * 0.3, sin(a * 2.0) * sz.y * 0.12)
	blob.set_target(p)
	blob.look_dir = Vector2.ZERO


func _idle_mode(delta: float) -> void:
	_idle += delta
	if can_sleep and interactive and not _asleep and _idle > SLEEP_AFTER:
		_asleep = true
		blob.set_expression("sleepy", 0.0)
		blob.look_dir = Vector2.ZERO
	if _asleep:
		# slow, deep breathing while asleep
		blob.set_target(_home + Vector2(0, _r * (0.05 + 0.04 * sin(_t * 1.6))))
		return

	_look_cd -= delta
	if _look_cd <= 0.0:
		_look_cd = _rng.randf_range(1.2, 3.2)
		blob.look_dir = Vector2.ZERO if _rng.randf() < 0.3 else Vector2.from_angle(_rng.randf_range(-PI, PI)) * _rng.randf_range(0.5, 1.0)

	if _hop_phase >= 0.0:
		_hop_phase += delta
		if _hop_phase < 0.12:
			# anticipation: squash down into the floor
			blob.set_target(_home + Vector2(0, _r * 0.3))
		else:
			blob.set_target(_home + Vector2(0, _r * 0.05))
			blob.apply_impulse(Vector2(_rng.randf_range(-0.6, 0.6) * _r, -_r * 10.5))
			if _rng.randf() < 0.5:
				blob.set_expression("happy", 0.6)
			_hop_phase = -1.0
		return
	_hop_cd -= delta
	if _hop_cd <= 0.0:
		_hop_cd = _rng.randf_range(2.8, 6.0)
		_hop_phase = 0.0


func _wake() -> void:
	_idle = 0.0
	if _asleep:
		_asleep = false
		blob.set_expression("idle", 0.0)
		blob.set_expression("surprised", 0.45)


func _gui_input(event: InputEvent) -> void:
	if not interactive or blob == null:
		return
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		var was_asleep := _asleep
		_wake()
		blob.poke(mb.position, 1.3)
		blob.apply_impulse(Vector2(0, -_r * 2.5))
		if not was_asleep:
			blob.set_expression("happy" if _rng.randf() < 0.7 else "excited", 0.7)
		var audio := get_node_or_null("/root/Audio")
		if audio != null:
			audio.play_sfx("squish", _rng.randf_range(0.92, 1.12))
		tapped.emit()
