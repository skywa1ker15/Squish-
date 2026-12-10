extends Node2D
## The gameplay screen. Router calls setup(params) then adds it to the tree.
## params: {"mode": "endless" | "daily"} (+ optional "seed", "theme", "modifier" overrides for tests).
##
## Tree (built in _ready):
##   Game ─ GameBackground (layer -10) ─ Camera (shake) ─ World (LevelGenerator, position.y = scroll)
##        ─ BlobTrail ─ Player (PlayerController: Blob A/B) ─ FxLayer ─ ScreenOverlay (5) ─ HUD (10)
##        ─ PauseMenu / ResultsPanel (20) ─ InputController
## The simulation runs in _process (delta clamped to 1/30) so motion is presented once per displayed frame on
## 60/90/120 Hz screens. Touch events arrive before _process in the same frame (Input.use_accumulated_input is
## off while the game is active) and are consumed at the top of the pipeline -> zero added latency.
## Per frame: input -> difficulty/scroll -> world.update_world -> cw rebuild -> blobs.step -> safe zones /
## bouncers / hazards (near miss, fever smash) / crush / out-of-bounds / dash / perfect squeeze ->
## droplets.update_field -> scoring, fever, zones, events -> HUD/FX/audio intensity.

const RunState := preload("res://scripts/game/run_state.gd")
const InputController := preload("res://scripts/game/input_controller.gd")
const PlayerController := preload("res://scripts/game/player_controller.gd")
const CameraRig := preload("res://scripts/game/camera_rig.gd")
const Hud := preload("res://scripts/game/hud.gd")
const PauseMenu := preload("res://scripts/game/pause_menu.gd")
const ResultsPanel := preload("res://scripts/game/results_panel.gd")
const Tutorial := preload("res://scripts/game/tutorial.gd")
const Art := preload("res://scripts/game/game_art.gd")
# v1.2 powerups
const Powerups := preload("res://scripts/game/powerups.gd")
const PowerupField := preload("res://scripts/game/powerup_field.gd")
const PowerupHud := preload("res://scripts/game/powerup_hud.gd")
const AdventureData := preload("res://scripts/adventure/adventure_data.gd")           # v1.2 adventure
const AdventureDirector := preload("res://scripts/adventure/adventure_director.gd")   # v1.2 adventure

const MAX_DT := 1.0 / 30.0            ## simulation delta clamp (long frames slow the game instead of tunnelling)
const SCROLL_RAMP := 1.4              ## seconds to reach full scroll speed after the first touch
const DEATH_DELAY := 1.0              ## real seconds between death and the results panel
const KNOCKBACK := 560.0
const STRETCH_SPEED := 1150.0
## pentatonic steps (semitones) for the rising combo note
const COMBO_SCALE: Array[int] = [0, 2, 4, 7, 9, 12, 14, 16, 19, 21, 24, 26, 28, 31]
const DANGER_DIST := 90.0             ## hazard surface distance where the blob starts to get nervous
const PERFECT_TOL := 12.0             ## px from the slot centre for a PERFECT squeeze
const NEAR_MISS_SLOWMO_COMBO := 15
const CLUTCH_TIME := 10.0
const RUSH_SCROLL := 1.35
const ZONE_COINS := 10
const EVENT_ANNOUNCE := 2.0
const EVENT_IDS: Array[String] = ["droplet_rain", "rush", "gauntlet", "chaser"]
const EVENT_INFO := {
	"droplet_rain": ["DROPLET RAIN", "Grab them all!", Color("5ab8ff"), 8.0],
	"rush": ["RUSH!", "Faster - double points!", Color("ff7a59"), 8.0],
	"gauntlet": ["GAUNTLET", "Survive for a reward chest", Color("9b6bff"), 12.0],
	"chaser": ["GOO MONSTER!", "Grab 3 gold drops to escape", Color("3fd8b4"), 10.0],
}
const QUALITY_NAMES := {"low": 0, "medium": 1, "high": 2}

var params: Dictionary = {}
var mode := "endless"
var daily: Dictionary = {}
var theme_id := "candy"
var modifier := "none"
var run_seed := 0
var effect_id := "pop"

var background: GameBackground
var camera: Camera2D
var world: LevelGenerator
var droplets: DropletField
var trail: BlobTrail
var player: Node2D
var fx: FxLayer
var overlay: ScreenOverlay
var hud: CanvasLayer
var tutorial: Control
var pause_menu: CanvasLayer
var results: CanvasLayer
var input: Node
var powerups: Node = null             ## v1.2 powerups: active power-ups, effects, micro goals (powerups.gd)
var pw_field: Node2D = null           ## v1.2 powerups: pickup bubbles (powerup_field.gd)
var pw_hud: Control = null            ## v1.2 powerups: chips / pickup popups / goal card (powerup_hud.gd)
var adventure: Node = null            ## v1.2 adventure: AdventureDirector when mode == "adventure"

var cw := CollisionWorld.new()
var run: RefCounted = RunState.new()
var state := "ready"                  ## ready | running | dying | results
var view := Vector2(Tuning.VIEW_W, Tuning.VIEW_H)
var scroll := 0.0
var scroll_speed := 0.0
var end_result: Dictionary = {}
var quality_auto := true              ## auto quality scaler active (Save setting "quality" == "auto")

# zones / events (public for tests & HUD)
var zone_themes: Array[String] = []
var current_zone_theme := "candy"
var event_id := ""                    ## active run event ("" = none)
var event_state := "idle"             ## idle | announce | active
var event_left := 0.0                 ## seconds left of the announce countdown / active event
var event_duration := 0.0
var dash_charge := 0.0                ## 0..1 (1 = release launches a dash)
var dash_cooldown := 0.0
var danger := 0.0                     ## 0 safe .. 1 touching a hazard (largest over blobs)

# feel
var _hitstop := 0.0
var _slow_left := 0.0
var _slow_scale := 1.0
var _safe_amt := 0.0
# rules
var _ramp := 0.0
var _crush_t: Array[float] = [0.0, 0.0]
var _bouncer_keys: Array[String] = ["", ""]
var _in_safe := false
var _stretch_cd := 0.0
var _was_fast := false
var _death_t := 0.0
var _sq_bands := {}                   ## int band key -> {"used": bool, "hit": bool, "done": bool}
var _in_sq_band := false
var _perfect := {}                    ## obstacle instance id -> {"min": float, "inside": bool, "hit": bool}
var _new_banner_cd := 0.0
var _best_announced := false
var _daily_met := false
var _last_hp_warned := false
var _track_sec := 0
var _droplet_pts := PackedVector2Array()
var _droplet_refresh := 0
var _cbuf := PackedVector2Array([Vector2.ZERO])
var _hz_dist: Array[float] = [INF, INF]       ## per blob: hazard surface distance (for faces)
var _hz_pos: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
# near miss
var _nm_obj := 0                      ## instance id of the hazard currently brushed (0 = none)
var _nm_hit := false
var _nm_pos := Vector2.ZERO
var _nm_cd := {}                      ## instance id -> game time of the last award
var _nm_slow_cd := 0.0
var _nervous_cd := 0.0
# dash
var _sq_hold := 0.0
var _dash_t := 0.0
var _dash_dir := Vector2.UP
var _drag_dir := Vector2.ZERO
var _charge_announced := false
var _charge_sfx := false              ## rising "charge" creak playing
var _smash_cd := {}                   ## instance id -> game time of the last smash attempt
# fever
var _fever_vis := 0.0
var _fever_overlay_sent := -1.0
# clutch
var _clutch_t := 0.0
var _clutch_done := false
# zones / events
var _zone_rng := RandomNumberGenerator.new()
var _event_rng := RandomNumberGenerator.new()
var _next_event_t := -1.0
var _last_event := ""
var _event_gold := 0
var _event_hits := 0
var _game_time := 0.0
# audio-reactive
var _intensity := 0.0
var _intensity_cd := 0.0
var _nm_heat := 0.0                   ## near-miss "heat" (decays) feeding the music intensity
var _last_beat := 0.0
var _beat_n := 0
# capability cache (other modules land their APIs independently)
var _cap := {}
# quality
var _q_last_us := 0
var _q_acc := 0.0
var _q_n := 0
var _q_good := 0.0
var _saved_accum := true
# perf
var _perf_us := 0
var _perf_frames := 0
var _perf_sec := {"input": 0, "world": 0, "collide": 0, "blobs": 0, "rules": 0, "droplets": 0, "present": 0}


func setup(p_params: Dictionary) -> void:
	params = p_params.duplicate()
	mode = str(params.get("mode", "endless"))
	if mode == "daily":
		daily = Progress.get_daily_challenge()
		run_seed = int(daily.get("seed", 1))
		theme_id = str(daily.get("theme", "candy"))
		modifier = str(daily.get("modifier", "none"))
	elif mode == "adventure":   # v1.2 adventure: level seed + world theme
		if not AdventureData.has_level(str(params.get("level_id", ""))):
			params["level_id"] = "w1_1"
		var alv: Dictionary = AdventureData.level(str(params.level_id))
		run_seed = int(alv.seed)
		theme_id = str(alv.theme)
		modifier = "none"
	else:
		mode = "endless"
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		run_seed = int(rng.randi() & 0x7fffffff)
		theme_id = Save.equipped("theme")
		modifier = "none"
	run_seed = int(params.get("seed", run_seed))
	theme_id = str(params.get("theme", theme_id))
	modifier = str(params.get("modifier", modifier))
	if not ThemeStyles.IDS.has(theme_id):
		theme_id = "candy"


func _ready() -> void:
	if params.is_empty() and mode == "endless" and run_seed == 0:
		setup({})
	Engine.time_scale = 1.0
	_saved_accum = Input.use_accumulated_input
	Input.use_accumulated_input = false
	view = get_viewport().get_visible_rect().size
	cw.bounds = Rect2(Vector2.ZERO, view)
	effect_id = Save.equipped("effect")
	run.configure(mode, theme_id, modifier, run_seed)
	_build_zone_order()
	_event_rng.seed = run_seed * 31 + 7

	background = GameBackground.new()
	background.name = "GameBackground"
	add_child(background)
	background.set_theme(theme_id, true)

	camera = CameraRig.new()
	camera.name = "Camera"
	add_child(camera)

	world = LevelGenerator.new()
	world.name = "World"
	add_child(world)
	world.setup(run_seed, theme_id, modifier)
	droplets = world.droplets
	droplets.collected.connect(_on_collected)
	world.pattern_started.connect(_on_pattern_started)

	trail = BlobTrail.new()
	trail.name = "BlobTrail"
	add_child(trail)

	player = PlayerController.new()
	player.name = "Player"
	add_child(player)
	var radius := Tuning.BLOB_RADIUS * (0.8 if modifier == "tiny" else 1.0)
	var spawn := Vector2(view.x * 0.5, view.y * 0.7)
	player.setup(spawn, radius, Save.equipped("skin"), Save.equipped("eyes"), view)
	player.split_spawned.connect(_on_split_spawned)
	player.merged.connect(_on_merged)
	for bl in [player.a, player.b]:
		(bl as Blob).impact.connect(_on_impact.bind(bl))
	trail.setup(Save.equipped("trail"), player.a.get_base_color())

	fx = FxLayer.new()
	fx.name = "FxLayer"
	add_child(fx)

	overlay = ScreenOverlay.new()
	overlay.name = "ScreenOverlay"
	add_child(overlay)
	if overlay.has_method("set_theme"):
		overlay.set_theme(theme_id)

	hud = Hud.new()
	hud.name = "HUD"
	add_child(hud)
	hud.setup(run, player, daily, Save.best_score)
	if mode == "adventure":
		hud.score_w.show_best = false

	tutorial = Tutorial.new()
	tutorial.name = "Tutorial"
	hud.add_child(tutorial)

	pause_menu = PauseMenu.new()
	pause_menu.name = "PauseMenu"
	add_child(pause_menu)
	pause_menu.resume_pressed.connect(resume)
	pause_menu.restart_pressed.connect(restart)
	pause_menu.home_pressed.connect(go_home)

	results = ResultsPanel.new()
	results.name = "ResultsPanel"
	add_child(results)
	results.play_again_pressed.connect(restart)
	results.home_pressed.connect(go_home)

	input = InputController.new()
	input.name = "Input"
	add_child(input)
	input.hud = hud
	input.view_width = view.x
	input.first_input.connect(_on_first_input)
	input.split_requested.connect(_on_split_requested)
	input.pause_requested.connect(_on_pause_requested)
	input.squeeze_changed.connect(_on_squeeze_changed)
	_pw_setup()   # v1.2 powerups
	if mode == "adventure":   # v1.2 adventure: course, objectives, checkpoint, finish, boss
		adventure = AdventureDirector.new()
		adventure.name = "Adventure"
		add_child(adventure)
		adventure.attach(self)

	_cache_caps()
	_apply_quality_setting()
	if not Save.settings_changed.is_connected(_on_setting):
		Save.settings_changed.connect(_on_setting)

	Progress.begin_run(mode)
	Audio.play_music(_music_for(theme_id))
	Audio.set_intensity(0.0)
	# opening: populate the world, pop the blob in, coach the drag
	world.update_world(0.0, scroll, 0.0, 0.0, _view_rect(), true)
	player.a.play_spawn()
	Audio.play_sfx("spawn")
	tutorial.show_drag_hint(spawn)
	_track_sec = 0
	_q_last_us = Time.get_ticks_usec()


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	Input.use_accumulated_input = _saved_accum
	if is_inside_tree() and get_tree().paused:
		get_tree().paused = false
	Audio.set_paused_filter(false)
	Audio.set_intensity(0.0)
	if _cap.get("audio_fever", false):
		Audio.call("set_fever", false)


func _view_rect() -> Rect2:
	return Rect2(Vector2.ZERO, view)


func _cache_caps() -> void:
	var b: Blob = player.a
	_cap = {
		"blob_react": b.has_method("react"), "blob_charge": b.has_method("set_charge"), "blob_dash": b.has_method("dash"),
		"blob_dashing": b.has_method("is_dashing"), "blob_fever": b.has_method("set_fever"),
		"blob_danger": b.has_method("set_danger"),
		"world_theme": world.has_method("set_theme"), "world_event": world.has_method("start_event"),
		"world_end_event": world.has_method("end_event"),
		"bg_pulse": background.has_method("pulse"), "bg_fever": background.has_method("set_fever"),
		"fx_near": fx.has_method("near_miss"), "fx_dash": fx.has_method("dash_burst"), "fx_smash": fx.has_method("smash"),
		"fx_zone": fx.has_method("zone_transition"), "fx_aura": fx.has_method("fever_aura"),
		"ov_fever": overlay.has_method("set_fever"), "ov_wipe": overlay.has_method("zone_wipe"),
		"audio_fever": Audio.has_method("set_fever"), "audio_beat": Audio.has_method("beat_phase"),
	}


func _music_for(id: String) -> String:
	return str(ThemeStyles.get_style(id).get("music", id))


# ====================================================================== quality

func _on_setting(key: String, _value: Variant) -> void:
	if key == "quality":
		_apply_quality_setting()


func _apply_quality_setting() -> void:
	var q: Variant = Save.get_setting("quality", "auto")
	var qs := str(q).to_lower()
	if Save.has_method("is_quality_auto") and Save.call("is_quality_auto"):
		quality_auto = true
	elif QUALITY_NAMES.has(qs):
		quality_auto = false
		Tuning.quality = int(QUALITY_NAMES[qs])
	elif q is int or q is float:
		quality_auto = false
		Tuning.quality = clampi(int(q), 0, 2)
	else:
		quality_auto = true
	_q_acc = 0.0
	_q_n = 0
	_q_good = 0.0


## Auto quality: average real frame time over 2 s windows; > 18.5 ms drops a tier, < 12 ms for 10 s raises one.
func _update_quality() -> void:
	var now := Time.get_ticks_usec()
	var ms := float(now - _q_last_us) / 1000.0
	_q_last_us = now
	if not quality_auto or state != "running" or get_tree().paused:
		_q_acc = 0.0
		_q_n = 0
		return
	if ms > 250.0:
		return                        # load hitch / app switch: not representative
	_q_acc += ms
	_q_n += 1
	if _q_acc < 2000.0:
		return
	var avg := _q_acc / float(_q_n)
	_q_acc = 0.0
	_q_n = 0
	if avg > 18.5:
		_q_good = 0.0
		if Tuning.quality > 0:
			Tuning.quality -= 1
	elif avg < 12.0:
		_q_good += 2.0
		if _q_good >= 10.0 and Tuning.quality < 2:
			Tuning.quality += 1
			_q_good = 0.0
	else:
		_q_good = 0.0


func _qn(n: int) -> int:
	return maxi(1, int(round(float(n) * [0.45, 0.72, 1.0][clampi(Tuning.quality, 0, 2)])))


# ====================================================================== main loop

func _process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	var ts := maxf(Engine.time_scale, 0.01)
	var rdt := minf(delta / ts, 0.1)
	var dt := minf(delta, MAX_DT)
	_update_quality()
	_update_time_scale(rdt)
	camera.update_shake(rdt)
	_safe_amt = move_toward(_safe_amt, 1.0 if (_in_safe and state == "running") else 0.0, rdt * 3.0)
	overlay.set_safe(_safe_amt)
	if state == "ready":
		tutorial.anchor = player.a.center
	_new_banner_cd = maxf(0.0, _new_banner_cd - rdt)
	if _hitstop > 0.0:
		_hitstop -= rdt
		input.consume(0.0)
		return
	_game_time += dt
	match state:
		"ready":
			_simulate(dt, false)
		"running":
			_simulate(dt, true)
		"dying":
			_death_t += rdt
			_simulate(dt, false)
			if _death_t >= DEATH_DELAY:
				_show_results()
		"results":
			scroll_speed = move_toward(scroll_speed, 0.0, dt * 400.0)
			_simulate(dt, false)
	_perf_us += Time.get_ticks_usec() - t0
	_perf_frames += 1


func _simulate(dt: float, running: bool) -> void:
	var t := Time.get_ticks_usec()
	var mv: Dictionary = input.consume(dt)
	input.split_mode = player.is_split()
	player.apply_input(mv, dt)
	_track_drag_dir(mv, dt)
	# difficulty & scroll
	if running:
		_ramp = minf(1.0, _ramp + dt / SCROLL_RAMP)
		var lvl: float = _difficulty()
		var target := minf(Tuning.SCROLL_BASE + Tuning.SCROLL_PER_LEVEL * lvl, Tuning.SCROLL_MAX)
		if modifier == "speed":
			target *= 1.3
		if adventure != null:   # v1.2 adventure (boss arena slows the scroll)
			target *= adventure.scroll_mult()
		if event_state == "active" and event_id == "rush":
			target *= RUSH_SCROLL
		scroll_speed = target * smoothstep(0.0, 1.0, _ramp)
		scroll_speed *= _pw_world_scale()   # v1.2 powerups: slowtime
	elif state == "dying":
		scroll_speed = move_toward(scroll_speed, 0.0, dt * 500.0)
	elif state == "ready":
		scroll_speed = 0.0
	scroll += scroll_speed * dt
	world.position.y = scroll
	world.hp_missing = int(run.hp) < int(run.max_hp)
	var rect := _view_rect()
	t = _perf_mark("input", t)
	world.update_world(dt * _pw_world_scale(), scroll, scroll_speed, _difficulty(), rect, float(run.time) < Tuning.GRACE_SECONDS)   # v1.2 powerups: slowtime dt
	t = _perf_mark("world", t)
	cw.clear()
	world.register_collisions(cw, rect)
	t = _perf_mark("collide", t)
	player.set_squeeze(input.squeeze_on and state != "dying")
	player.step(dt, cw)
	t = _perf_mark("blobs", t)
	_update_danger()
	if running:
		_check_rules(dt)
		_update_dash(dt)
		_update_fever(dt)
		_update_clutch(dt)
	_pw_update(dt, running)   # v1.2 powerups (before droplets: magnet pull)
	t = _perf_mark("rules", t)
	var blobs: Array = player.get_blobs() if (state == "running" or state == "ready") else []
	droplets.update_field(dt, blobs, rect)
	var ev: Dictionary = run.tick(dt, scroll_speed, running)
	t = _perf_mark("droplets", t)
	if running:
		_on_tick_events(ev, dt)
		if adventure == null:
			_update_zones()
		else:
			adventure.tick(dt)   # v1.2 adventure (no zones; scripted events only)
		_update_events(dt)
	_present(dt)
	_update_audio_reactive(dt)
	_perf_mark("present", t)


func _perf_mark(key: String, t: int) -> int:
	var now := Time.get_ticks_usec()
	_perf_sec[key] = int(_perf_sec[key]) + (now - t)
	return now


func _track_drag_dir(mv: Dictionary, dt: float) -> void:
	var m: Vector2 = mv.main
	if m.length_squared() > 0.25:
		_drag_dir = _drag_dir.lerp(m.normalized(), 1.0 - exp(-dt * 14.0))
	else:
		_drag_dir *= exp(-dt * 2.5)


## Nearest hazard per blob (centre broadphase): drives blob.set_danger, face surprise and the near-miss check.
func _update_danger() -> void:
	var blobs: Array = player.get_blobs()
	var dmax := 0.0
	for i in 2:
		_hz_dist[i] = INF
	if state == "dying" or state == "results":
		danger = 0.0
		return
	for i in blobs.size():
		var b := blobs[i] as Blob
		_cbuf[0] = b.center
		var reach := b.radius * 2.2 + DANGER_DIST
		var h := cw.hazard_nearest(_cbuf, reach)
		var d01 := 0.0
		if not h.is_empty():
			var surf := float(h.dist) - b.radius
			_hz_dist[i] = surf
			_hz_pos[i] = h.point
			var o: Object = h.get("obstacle")
			if o != null and is_instance_valid(o) and o is Node2D:
				_hz_pos[i] = (o as Node2D).global_position
			d01 = 1.0 - clampf(surf / DANGER_DIST, 0.0, 1.0)
		if _cap.blob_danger:
			b.call("set_danger", d01)
		dmax = maxf(dmax, d01)
	danger = dmax


func _check_rules(dt: float) -> void:
	_nm_slow_cd = maxf(0.0, _nm_slow_cd - dt)
	var blobs: Array = player.get_blobs()
	# safe zones: immunity + energy regen
	var safe := false
	for bl in blobs:
		var b := bl as Blob
		var s := cw.in_safe_zone(b.center)
		b.in_safe_zone = s
		safe = safe or s
	if safe and not _in_safe:
		Audio.play_sfx("safe_zone")
		Audio.haptic("light")
		Progress.track("safe_zone")
		fx.ring(player.center(), Art.C_SKY.lightened(0.3), 110.0, 6.0, 0.45)
	_in_safe = safe
	if safe:
		run.add_energy(Tuning.SAFE_ZONE_ENERGY_PER_SEC * dt)
	# bounce pads (sound / stats; the blob applies the impulse itself)
	for i in blobs.size():
		var b := blobs[i] as Blob
		var key := ""
		if not cw.bouncers.is_empty():
			var hit := cw.bouncer_query(b.center, b.radius * 0.9)
			if not hit.is_empty():
				key = str(hit.obstacle.get_instance_id()) if hit.obstacle != null else str(hit.rect)
		if key != "" and key != _bouncer_keys[i]:
			Audio.play_sfx("boing")
			Audio.haptic("light")
			Progress.track("bounce_pad")
			run.bounce_pads += 1
			camera.add_trauma(0.18)
			fx.ring(b.center + Vector2(0, b.radius * 0.6), Art.C_LEMON, 90.0, 7.0, 0.35)
		_bouncer_keys[i] = key
	# hazards (points + centre, with forgiveness margin) -- only when something is near (broadphase above)
	var near_any := false
	for i in blobs.size():
		var b := blobs[i] as Blob
		if _hz_dist[i] > b.radius * 1.2 + Tuning.NEAR_MISS_DIST:
			continue
		near_any = true
		var h := cw.hazard_query(b.points, Tuning.HAZARD_MARGIN)
		if h.is_empty():
			_cbuf[0] = b.center
			h = cw.hazard_query(_cbuf, Tuning.HAZARD_MARGIN)
		if not h.is_empty():
			var o: Object = h.get("obstacle")
			if powerups != null and powerups.hazard_touch(o, h.point, b):   # v1.2 powerups: giant / ghost
				continue
			if run.fever_active():
				_fever_touch(o, h.point, b)
				continue
			var cause := "Hazard"
			if o != null and is_instance_valid(o) and "display_name" in o:
				cause = str(o.get("display_name"))
			_nm_hit = true
			_hit(b, cause, h.point, h.normal, false)
			break
	if state != "running":
		return
	_check_near_miss(blobs, near_any and not _pw_blocks_near_miss())   # v1.2 powerups
	# crush
	blobs = player.get_blobs()
	for i in blobs.size():
		var b := blobs[i] as Blob
		if b.compression() < Tuning.CRUSH_RATIO:
			_crush_t[i] += dt
		else:
			_crush_t[i] = 0.0
		if _crush_t[i] > Tuning.CRUSH_TIME:
			_crush_t = [0.0, 0.0]
			_hit(b, "Crushed", b.center, Vector2.UP, true)
			return
	# pushed out of the bottom
	for bl in blobs:
		var b := bl as Blob
		if b.center.y > view.y + Tuning.BOTTOM_KILL_MARGIN:
			_hit(b, "Fell behind", Vector2(b.center.x, view.y), Vector2.UP, true)
			return
	_check_squeeze_passes()
	_check_perfect()
	# stretch whoosh when flung fast
	_stretch_cd = maxf(0.0, _stretch_cd - dt)
	var fast := false
	for bl in blobs:
		fast = fast or (bl as Blob).velocity.length_squared() > STRETCH_SPEED * STRETCH_SPEED
	if fast and not _was_fast and _stretch_cd <= 0.0:
		Audio.play_sfx("stretch", 1.0, -7.0)
		_stretch_cd = 0.35
	_was_fast = fast


# ---------------------------------------------------------------------- near miss

## A near miss is awarded when a hazard that came within NEAR_MISS_DIST of the body is left behind without a
## hit (per-obstacle cooldown) -- hugging a hazard pays once, not every frame.
func _check_near_miss(blobs: Array, near_any: bool) -> void:
	var cur := 0
	var cur_pos := Vector2.ZERO
	if near_any and not run.fever_active():
		for bl in blobs:
			var b := bl as Blob
			var h := cw.hazard_nearest(b.points, Tuning.NEAR_MISS_DIST)
			if not h.is_empty():
				var o: Object = h.get("obstacle")
				cur = o.get_instance_id() if o != null else 1
				cur_pos = h.point
				break
	if cur == _nm_obj:
		if cur != 0:
			_nm_pos = cur_pos
		return
	# the brushed hazard changed (or is gone): resolve the previous one
	if _nm_obj != 0 and not _nm_hit and float(run.invuln) <= 0.0:
		var last := float(_nm_cd.get(_nm_obj, -100.0))
		if _game_time - last >= Tuning.NEAR_MISS_COOLDOWN:
			_nm_cd[_nm_obj] = _game_time
			_award_near_miss(_nm_pos)
	_nm_obj = cur
	_nm_pos = cur_pos
	_nm_hit = false
	if _nm_cd.size() > 48:
		_nm_cd.clear()


func _award_near_miss(pos: Vector2) -> void:
	var res: Dictionary = run.add_near_miss()
	_nm_heat = minf(0.45, _nm_heat + 0.18)
	Progress.track("near_miss")
	Audio.play_sfx("near_miss" if Audio.has_sfx("near_miss") else "whoosh", 1.0 + randf() * 0.1, -3.0)
	Audio.haptic("tick")
	var c: Vector2 = player.center()
	hud.popup(pos.lerp(c, 0.4), "CLOSE!", "+%d" % int(res.points), Art.C_SKY)
	camera.kick((c - pos), 0.35)
	if _cap.fx_near:
		fx.call("near_miss", pos)
	else:
		fx.ring(pos, Color(1, 1, 1, 0.8), 60.0, 4.0, 0.3)
	_react("near_miss")
	if int(run.combo) >= NEAR_MISS_SLOWMO_COMBO and _nm_slow_cd <= 0.0:
		_nm_slow_cd = 4.0
		slowmo(0.5, 0.12)
	if bool(res.fever_full):
		start_fever()


# ---------------------------------------------------------------------- perfect squeeze

func _check_perfect() -> void:
	var c: Vector2 = player.center()
	var live := {}
	for o in world.get_obstacles():
		if not (o as Object).has_method("get_slot_center_x"):
			continue
		var id: int = o.get_instance_id()
		var yr := _slot_screen_range(o)
		if yr.y < c.y - 600.0 or yr.x > c.y + 600.0:
			continue
		live[id] = true
		var st: Dictionary = _perfect.get(id, {})
		if st.is_empty():
			st = {"min": INF, "inside": false, "hit": false, "done": false}
			_perfect[id] = st
		if st.done:
			continue
		if c.y >= yr.x - 4.0 and c.y <= yr.y + 4.0:
			st.inside = true
			st.min = minf(float(st.min), absf(c.x - float(o.call("get_slot_center_x"))))
		elif st.inside and c.y < yr.x:
			st.done = true
			if float(st.min) <= PERFECT_TOL and not st.hit and float(run.invuln) <= 0.0:
				_award_perfect(c)
	for k in _perfect.keys():
		if not live.has(k):
			_perfect.erase(k)


## slot_y_range() may come back in world-local or screen coordinates: pick whichever lies on the obstacle.
func _slot_screen_range(o: Object) -> Vector2:
	var n := o as Node2D
	var oy := n.position.y
	var h := float(n.get("height")) if "height" in n else 120.0
	if o.has_method("slot_y_range"):
		var r: Vector2 = o.call("slot_y_range")
		var mid := (r.x + r.y) * 0.5
		if absf(mid - oy) <= absf(mid - (oy + scroll)):
			r += Vector2(scroll, scroll)
		return Vector2(minf(r.x, r.y), maxf(r.x, r.y))
	return Vector2(oy + scroll - h * 0.5, oy + scroll + h * 0.5)


func _award_perfect(pos: Vector2) -> void:
	var res: Dictionary = run.add_perfect()
	Progress.track("perfect")
	Audio.play_sfx("perfect" if Audio.has_sfx("perfect") else "milestone", _combo_pitch(int(run.combo)), -2.0, 0.0)
	Audio.haptic("medium")
	hud.popup(pos + Vector2(0, -70), "PERFECT!", "+%d" % int(res.points), Art.C_MINT)
	fx.ring(pos, Art.C_MINT.lightened(0.3), 130.0, 8.0, 0.4)
	fx.burst(pos, Art.C_MINT.lightened(0.2), _qn(14), 320.0, 7.0, "star", 0.0, 0.5)
	camera.punch(0.025)
	_react("celebrate")
	if bool(res.fever_full):
		start_fever()


# ---------------------------------------------------------------------- dash

func _update_dash(dt: float) -> void:
	dash_cooldown = maxf(0.0, dash_cooldown - dt)
	_dash_t = maxf(0.0, _dash_t - dt)
	var can_charge: bool = input.squeeze_on and not player.is_split() and player.state == "single" \
		and dash_cooldown <= 0.0 and not _in_sq_band
	if can_charge:
		_sq_hold += dt
	elif _in_sq_band or player.is_split():
		_sq_hold = 0.0
	var c := clampf(_sq_hold / Tuning.DASH_CHARGE_TIME, 0.0, 1.0)
	# visuals start a beat late so a quick squeeze never flashes the charge ring
	var shown := c if _sq_hold > 0.1 else 0.0
	if shown > 0.0 and not _charge_sfx:
		_charge_sfx = true
		Audio.play_sfx("charge" if Audio.has_sfx("charge") else "stretch", 1.0, -4.0, 0.0)
	elif shown <= 0.0 and _charge_sfx:
		_stop_charge_sfx()
	if absf(shown - dash_charge) > 0.001:
		dash_charge = shown
		if _cap.blob_charge:
			player.a.call("set_charge", dash_charge)
	if c >= 1.0 and not _charge_announced:
		_charge_announced = true
		Audio.play_sfx("ui_toggle", 1.4, -8.0)
		Audio.haptic("light")
		_react("charge")
		hud.dash_ready_flash()
	if _dashing():
		_dash_smash()


func _stop_charge_sfx() -> void:
	if _charge_sfx:
		_charge_sfx = false
		if Audio.has_method("stop_sfx"):
			Audio.call("stop_sfx", "charge")


func _dashing() -> bool:
	if _dash_t > 0.0:
		return true
	return _cap.blob_dashing and bool(player.a.call("is_dashing"))


func _try_dash() -> void:
	var full := _sq_hold >= Tuning.DASH_CHARGE_TIME and dash_charge >= 0.99
	_sq_hold = 0.0
	_charge_announced = false
	_stop_charge_sfx()
	if dash_charge > 0.0:
		dash_charge = 0.0
		if _cap.blob_charge:
			player.a.call("set_charge", 0.0)
	if not full or state != "running" or player.is_split() or dash_cooldown > 0.0:
		return
	var dir := _drag_dir.normalized() if _drag_dir.length() > 0.3 else Vector2.UP
	_dash_dir = dir
	_dash_t = Tuning.DASH_TIME
	dash_cooldown = Tuning.DASH_COOLDOWN
	var b: Blob = player.a
	if _cap.blob_dash:
		b.call("dash", dir)
	else:
		b.apply_impulse(dir * Tuning.DASH_SPEED)
	player.dash_target(dir, Tuning.DASH_SPEED * Tuning.DASH_TIME)
	run.dashes += 1
	Progress.track("dash")
	Audio.play_sfx("dash" if Audio.has_sfx("dash") else "whoosh", 1.0, -1.0)
	Audio.haptic("medium")
	camera.kick(dir, 1.0)
	camera.punch(0.02)
	var col := b.get_base_color().lightened(0.25)
	if _cap.fx_dash:
		fx.call("dash_burst", b.center, dir, col)
	else:
		fx.burst(b.center - dir * b.radius, col, _qn(12), 260.0, 7.0, "circle", 0.0, 0.4)
		fx.ring(b.center, Color(1, 1, 1, 0.7), 90.0, 6.0, 0.3)


## While dashing: breakable obstacles (jelly walls) in front of the blob are smashed.
func _dash_smash() -> void:
	var b: Blob = player.a
	var front := b.center + _dash_dir * b.radius
	for p in [front, b.center]:
		var o: Object = cw.solid_at(p, 14.0)
		if o != null and _is_breakable(o):
			_smash(o, p, b)
			return
	_cbuf[0] = front
	var h := cw.hazard_nearest(_cbuf, 14.0)
	if not h.is_empty():
		var o2: Object = h.get("obstacle")
		if o2 != null and _is_breakable(o2):
			_smash(o2, h.point, b)


func _is_breakable(o: Object) -> bool:
	if not is_instance_valid(o) or not o.has_method("smash"):
		return false
	if "breakable" in o:
		return bool(o.get("breakable"))
	return "kind" in o and str(o.get("kind")) == "jelly_wall"


## Ask the obstacle to break; rewards once per obstacle.
func _smash(o: Object, p: Vector2, b: Blob) -> bool:
	var id := o.get_instance_id()
	if _game_time - float(_smash_cd.get(id, -100.0)) < 0.5:
		return false
	_smash_cd[id] = _game_time
	if _smash_cd.size() > 48:
		_smash_cd.clear()
		_smash_cd[id] = _game_time
	if not bool(o.call("smash", p)):
		return false
	var res: Dictionary = run.add_smash()
	Progress.track("smash")
	Audio.play_sfx("smash" if Audio.has_sfx("smash") else "hit", 1.1, -2.0)
	Audio.haptic("medium")
	var col := b.get_base_color() if not run.fever_active() else Art.C_GOLD
	if _cap.fx_smash:
		fx.call("smash", p, col)
	else:
		fx.burst(p, col, _qn(16), 380.0, 9.0, "goo", 500.0, 0.6)
	camera.add_trauma(0.3)
	hud.popup(p + Vector2(0, -50), "SMASH!", "+%d" % int(res.points), Art.C_CORAL)
	if bool(res.fever_full):
		start_fever()
	return true


# ---------------------------------------------------------------------- fever

## Touching a hazard during fever smashes it (if the obstacle supports it) and never hurts.
func _fever_touch(o: Object, p: Vector2, b: Blob) -> void:
	if o != null and is_instance_valid(o) and o.has_method("smash"):
		_smash(o, p, b)


func start_fever() -> void:
	if state != "running" or run.fever_active():
		return
	run.start_fever()
	Progress.track("fever")
	hud.banner("FEVER!", "Smash everything!", Art.C_GOLD, "fever")
	if _cap.audio_fever:
		Audio.call("set_fever", true)
	Audio.play_sfx("fever_start" if Audio.has_sfx("fever_start") else "combo_big")
	Audio.haptic("success")
	if Audio.has_method("duck_music"):
		Audio.call("duck_music", -4.0, 0.6)
	for bl in [player.a, player.b]:
		if _cap.blob_fever:
			(bl as Blob).call("set_fever", true)
	if _cap.bg_fever:
		background.call("set_fever", true)
	var c: Vector2 = player.center()
	overlay.flash(Color(1.0, 0.85, 0.3, 0.45), 0.35)
	fx.celebrate(Vector2(view.x * 0.5, view.y * 0.45), 3)
	fx.ring(c, Art.C_GOLD, view.y * 0.6, 14.0, 0.6)
	camera.punch(0.05)
	camera.add_trauma(0.35)
	slowmo(0.4, 0.3)
	_react("celebrate")


func _end_fever() -> void:
	if _cap.audio_fever:
		Audio.call("set_fever", false)
	Audio.play_sfx("fever_end" if Audio.has_sfx("fever_end") else "unsqueeze", 1.0, -4.0)
	for bl in [player.a, player.b]:
		if _cap.blob_fever:
			(bl as Blob).call("set_fever", false)
	if _cap.bg_fever:
		background.call("set_fever", false)
	# a short grace so the blob isn't popped by the hazard it was smashing through
	run.invuln = maxf(float(run.invuln), 0.8)


func _update_fever(dt: float) -> void:
	var on: bool = run.fever_active()
	_fever_vis = move_toward(_fever_vis, 1.0 if on else 0.0, dt * (5.0 if on else 1.5))
	if _cap.ov_fever and absf(_fever_vis - _fever_overlay_sent) > 0.01:
		_fever_overlay_sent = _fever_vis
		overlay.call("set_fever", _fever_vis)
	if on and _cap.fx_aura:
		for bl in player.get_blobs():
			var b := bl as Blob
			fx.call("fever_aura", b.center, b.radius * 1.6)
	if on and _cap.blob_fever and player.is_split():
		player.b.call("set_fever", true)


# ---------------------------------------------------------------------- clutch

## Surviving CLUTCH_TIME seconds on the last heart pays a bonus once per low-HP episode.
func _update_clutch(dt: float) -> void:
	if int(run.hp) == 1 and int(run.max_hp) > 1:
		_clutch_t += dt
		if _clutch_t >= CLUTCH_TIME and not _clutch_done:
			_clutch_done = true
			var pts: int = run.add_clutch()
			hud.banner("CLUTCH!", "+%s survivor bonus" % Art.thousands(pts), Art.C_CORAL, "best")
			hud.pop_score()
			Audio.play_sfx("reward")
			Audio.haptic("success")
			fx.celebrate(player.center(), 2)
			_react("relief")
	else:
		_clutch_t = 0.0
		_clutch_done = false


## A blob got hurt (cause = death-cause text). respawn = crushed / fell out: move to a safe spot.
func _hit(b: Blob, cause: String, pos: Vector2, normal: Vector2, respawn: bool) -> void:
	var immune: bool = _in_safe or float(run.invuln) > 0.0 or (run.fever_active() and not respawn)
	if not immune and powerups != null and powerups.absorb_hit(b, pos, normal, respawn):   # v1.2 powerups: shield
		immune = true
	if not immune and run.take_hit():
		for k in _sq_bands:
			_sq_bands[k].hit = true
		for k in _perfect:
			_perfect[k].hit = true
		_event_hits += 1
		Progress.track("hit")
		_hitstop = Tuning.HITSTOP
		camera.add_trauma(0.62)
		camera.punch(0.03)
		overlay.damage_pulse()
		Audio.play_sfx("hit")
		Audio.haptic("heavy")
		fx.splash(pos, normal, b.get_base_color(), 1.4)
		fx.burst(pos, b.get_base_color(), _qn(14), 340.0, 9.0, "circle", 600.0, 0.6)
		player.flash_expression("hurt", 0.7, b)
		if int(run.hp) <= 0:
			run.death_cause = cause
			if adventure != null and adventure.try_checkpoint_respawn():   # v1.2 adventure
				return
			_die()
			return
		if not respawn:
			b.apply_impulse(normal.normalized() * KNOCKBACK if normal != Vector2.ZERO else Vector2(0, KNOCKBACK))
		if player.is_split():
			player.request_merge()
		if int(run.hp) == 1 and int(run.max_hp) > 1 and not _last_hp_warned:
			_last_hp_warned = true
			hud.banner("LAST HEART!", "Survive 10 s for a bonus", Art.C_HEART, "warn")
			Audio.play_sfx("warning")
	elif not respawn:
		return
	if respawn:
		_respawn()


func _respawn() -> void:
	var p := _find_safe_spot()
	player.respawn_at(p)
	_crush_t = [0.0, 0.0]
	trail.clear()
	Audio.play_sfx("spawn")
	fx.ring(p, Color.WHITE, 120.0, 8.0, 0.45)
	fx.burst(p, player.a.get_base_color().lightened(0.3), _qn(12), 220.0, 7.0, "star", 0.0, 0.5)
	if float(run.invuln) <= 0.0:
		run.invuln = Tuning.INVULN_TIME
	if run.fever_active() and _cap.blob_fever:
		player.a.call("set_fever", true)


func _find_safe_spot() -> Vector2:
	var r: float = player.base_radius
	var pref := Vector2(clampf(player.center().x, view.x * 0.2, view.x * 0.8), view.y * 0.68)
	var best := pref
	var best_score := -INF
	var best_clear := -INF
	var best_any := pref
	for yi in 7:
		var y := view.y * (0.5 + 0.05 * yi)
		for xi in 7:
			var p := Vector2(view.x * (0.14 + 0.72 * xi / 6.0), y)
			var clear := _clearance(p)
			if clear > best_clear:
				best_clear = clear
				best_any = p
			if clear < r * 1.7:
				continue
			var sc := minf(clear, 240.0) - p.distance_to(pref) * 0.25
			if sc > best_score:
				best_score = sc
				best = p
	return best if best_score > -INF else best_any


func _clearance(p: Vector2) -> float:
	var best := 9999.0
	for s in cw.solids:
		if (s.rect as Rect2).grow(300.0).has_point(p):
			best = minf(best, Geo.sdf(p, s.shape))
	for h in cw.hazards:
		if (h.rect as Rect2).grow(300.0).has_point(p):
			best = minf(best, Geo.sdf(p, h.shape) - 40.0)
	return best


func _check_squeeze_passes() -> void:
	var c: Vector2 = player.center()
	var live := {}
	_in_sq_band = false
	for band in world.get_bands():
		var bd := band as Dictionary
		if str(bd.get("hint", "")) != "squeeze":
			continue
		var key := int(bd.bottom) * 1024 + (hash(bd.id) & 1023)
		live[key] = true
		if not _sq_bands.has(key):
			_sq_bands[key] = {"used": false, "hit": false, "done": false}
		var st: Dictionary = _sq_bands[key]
		if st.done:
			continue
		var top := float(bd.top) + scroll
		var bottom := float(bd.bottom) + scroll
		if c.y > top and c.y < bottom:
			_in_sq_band = true
			if float(player.a.squeeze) > 0.5:
				st.used = true
		if top > c.y + float(player.a.radius):
			st.done = true
			if st.used and not st.hit:
				run.squeeze_passes += 1
				Progress.track("squeeze_pass")
				fx.float_text(c + Vector2(0, -80), "SQUEEZE!", Art.C_MINT.lightened(0.2), 40, 0.9)
				Audio.play_sfx("whoosh", 1.2, -6.0)
	for k in _sq_bands.keys():
		if not live.has(k):
			_sq_bands.erase(k)


func _on_tick_events(ev: Dictionary, _dt: float) -> void:
	var lost := int(ev.get("combo_lost", 0))
	if lost >= 5:
		hud.combo_lost(lost)
		Audio.play_sfx("ui_back", 0.8, -10.0)
	if bool(ev.get("fever_end", false)):
		_end_fever()
	var su := int(ev.get("streak_up", 0))
	if su > 0:
		hud.streak_up(su, float(run.streak_mult()))
		Audio.play_sfx("milestone", 1.0 + 0.08 * su, -6.0)
		Audio.haptic("light")
	var ms := int(ev.get("score_milestone", 0))
	if ms > 0:
		hud.banner(Art.thousands(ms), "MILESTONE!", Art.C_LEMON, "milestone")
		Audio.play_sfx("milestone")
		Audio.haptic("light")
		Progress.track("milestone", ms)
		fx.celebrate(Vector2(view.x * 0.5, view.y * 0.3), 1)
	var sc: int = run.score()
	if not _best_announced and Save.best_score > 0 and sc > Save.best_score:
		_best_announced = true
		hud.new_best_flash()
		hud.banner("NEW BEST!", "", Art.C_LEMON, "best")
		Audio.play_sfx("new_best", 1.0, -3.0)
		Audio.haptic("success")
		fx.celebrate(Vector2(view.x * 0.5, view.y * 0.22), 2)
		_react("celebrate")
	# once-per-second progress events
	var sec := int(run.time)
	if sec > _track_sec:
		_track_sec = sec
		Progress.track("time", sec)
		Progress.track("no_hit_time", int(run.no_hit_time))
		Progress.track("score", sc)
		if mode == "daily" and not _daily_met and _objective_met():
			_daily_met = true
			hud.banner("DAILY GOAL!", "Challenge complete", Art.C_MINT, "best")
			Audio.play_sfx("reward")
			Audio.haptic("success")
			fx.celebrate(Vector2(view.x * 0.5, view.y * 0.3), 3)
		if sec == 22 and not Save.get_flag("tut_dash"):
			var h: Array = Tutorial.take_hint("dash")
			if not h.is_empty():
				hud.hint(h[0], h[1], h[2])


func _objective_met() -> bool:
	if daily.is_empty():
		return false
	var d: Dictionary = run.to_run_dict()
	if Progress.daily_objective_met(d):
		return true
	return run.objective_value(str(daily.get("objective", "score"))) >= int(daily.get("target", 1 << 30))


func _present(dt: float) -> void:
	var blobs: Array = player.get_blobs()
	trail.drift = Vector2(0, scroll_speed)
	var blink := float(run.invuln) > 0.0 and state == "running"
	for i in blobs.size():
		var b := blobs[i] as Blob
		if not b.dead:
			trail.feed(b.center, b.radius, b.velocity, dt, i)
		b.blink_invuln = blink
	_droplet_refresh -= 1
	if _droplet_refresh <= 0:
		_droplet_refresh = 4
		_droplet_pts = droplets.get_positions()
		var off := world.position
		for i in _droplet_pts.size():
			_droplet_pts[i] += off
	player.update_faces(dt, cw, _droplet_pts, int(run.combo), _hz_dist, _hz_pos)
	background.set_scroll(scroll, clampf(scroll_speed / Tuning.SCROLL_MAX, 0.0, 1.0))
	if state == "running" or state == "ready":
		hud.set_dash(dash_charge, dash_cooldown / Tuning.DASH_COOLDOWN)


## Music intensity follows speed / combo / fever / danger; the background pulses on the beat.
func _update_audio_reactive(dt: float) -> void:
	var target := 0.0
	if state == "running":
		var sp := clampf(scroll_speed / Tuning.SCROLL_MAX, 0.0, 1.0)
		_nm_heat = maxf(0.0, _nm_heat - dt * 0.12)
		target = clampf(0.35 * sp + 0.25 * minf(float(run.combo) / 25.0, 1.0) + 0.25 * danger + _nm_heat, 0.0, 1.0)
		if run.fever_active() or (event_state == "active" and event_id != ""):
			target = 1.0
	_intensity = lerpf(_intensity, target, 1.0 - exp(-dt * 3.0))
	_intensity_cd -= dt
	if _intensity_cd <= 0.0:
		_intensity_cd = 0.1
		Audio.set_intensity(_intensity)
	if _cap.audio_beat and _cap.bg_pulse and state == "running":
		var ph := float(Audio.call("beat_phase"))
		if ph < _last_beat - 0.5:
			_beat_n += 1
			var s := 0.25 + 0.45 * _intensity + (0.3 if _beat_n % 4 == 0 else 0.0)
			background.call("pulse", s)
		_last_beat = ph


# ====================================================================== zones

func _build_zone_order() -> void:
	_zone_rng.seed = run_seed * 7 + 13
	var others: Array[String] = []
	for id in ThemeStyles.IDS:
		if str(id) != theme_id:
			others.append(str(id))
	for i in range(others.size() - 1, 0, -1):
		var j := _zone_rng.randi_range(0, i)
		var tmp := others[i]
		others[i] = others[j]
		others[j] = tmp
	zone_themes = [theme_id]
	zone_themes.append_array(others)
	current_zone_theme = theme_id


func zone_theme(idx: int) -> String:
	if mode == "daily" or zone_themes.is_empty():
		return theme_id
	return zone_themes[idx % zone_themes.size()]


func _update_zones() -> void:
	var z := int(floor(float(run.distance) / Tuning.ZONE_DISTANCE))
	if z > int(run.zone):
		_enter_zone(z)


## Test / profiler hook: jump straight to zone idx.
func force_zone(idx: int) -> void:
	if idx > int(run.zone):
		run.distance = maxf(float(run.distance), Tuning.ZONE_DISTANCE * idx)
		_enter_zone(idx)


## v1.2: weather that suits each theme (first entry is the most common).
const ZONE_WEATHER := {
	"candy": ["", "bubbles", "leaves"], "bubble": ["bubbles", ""], "neon": ["rain", "", "fog"],
	"ocean": ["bubbles", "", "fog"], "galaxy": ["stardust", ""], "jungle": ["leaves", "fireflies", "rain"],
	"crystal": ["snow", "stardust"], "sunset": ["leaves", "", "fireflies"], "aurora": ["snow", "stardust"],
	"lava": ["embers", "fog"],
}


## Zones after the first get a seeded time of day and theme-appropriate weather so long runs keep changing.
func _zone_atmosphere(z: int, theme: String) -> void:
	if mode == "adventure" or z <= 0 or background == null:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = run_seed * 31 + z * 977
	if background.has_method("set_variant"):
		var n := int(background.call("variant_count")) if background.has_method("variant_count") else 4
		background.call("set_variant", (z + rng.randi_range(0, n - 1)) % n)
	if background.has_method("set_weather"):
		var opts: Array = ZONE_WEATHER.get(theme, [""])
		background.call("set_weather", str(opts[rng.randi_range(0, opts.size() - 1)]))


func _enter_zone(z: int) -> void:
	run.zone = z
	var id := zone_theme(z)
	var st: Dictionary = ThemeStyles.get_style(id)
	var col: Color = st.get("bg_accent", Art.C_PINK)
	if id != current_zone_theme:
		current_zone_theme = id
		background.set_theme(id)
		if _cap.world_theme:
			world.call("set_theme", id)
		overlay.set_theme(id)
		Audio.play_music(_music_for(id), 1.6)
	_zone_atmosphere(z, id)   # v1.2: time of day + weather per zone
	run.bonus_coins += ZONE_COINS
	Progress.track("zone", z + 1)
	hud.zone_banner(z + 1, str(st.get("name", id.capitalize())), col, ZONE_COINS)
	Audio.play_sfx("zone_change" if Audio.has_sfx("zone_change") else "milestone")
	if Audio.has_method("duck_music"):
		Audio.call("duck_music", -5.0, 0.8)
	Audio.haptic("success")
	if _cap.fx_zone:
		fx.call("zone_transition", col)
	if _cap.ov_wipe:
		overlay.call("zone_wipe", col)
	else:
		overlay.flash(Color(col, 0.3), 0.4)
	_react("celebrate")
	if _next_event_t < 0.0:
		_next_event_t = float(run.time) + 10.0 + _event_rng.randf() * 6.0


# ====================================================================== run events

func _event_candidates() -> Array[String]:
	var out: Array[String] = []
	for id in EVENT_IDS:
		if id == _last_event:
			continue
		if id != "rush" and not _cap.world_event:
			continue
		out.append(id)
	if out.is_empty():
		out.append("rush")
	return out


func _update_events(dt: float) -> void:
	match event_state:
		"idle":
			if _next_event_t >= 0.0 and float(run.time) >= _next_event_t:
				var c := _event_candidates()
				announce_event(c[_event_rng.randi_range(0, c.size() - 1)])
		"announce":
			event_left -= dt
			if event_left <= 0.0:
				_begin_event()
		"active":
			event_left -= dt
			var world_done: bool = _cap.world_event and "current_event" in world and str(world.get("current_event")) == "" \
				and event_duration - event_left > 1.0
			if event_left <= 0.0 or world_done:
				_finish_event(false)


func announce_event(id: String) -> void:
	if event_state != "idle" or not EVENT_INFO.has(id):
		return
	event_id = id
	event_state = "announce"
	event_left = EVENT_ANNOUNCE
	var info: Array = EVENT_INFO[id]
	hud.event_announce(info[0], info[1], info[2], EVENT_ANNOUNCE)
	Audio.play_sfx("event_start" if Audio.has_sfx("event_start") else "warning", 1.0, -3.0)
	Audio.haptic("light")


## Test / profiler hook: skip the announcement.
func start_event_now(id: String) -> void:
	if event_state == "active":
		_finish_event(false)
	event_state = "idle"
	announce_event(id)
	_begin_event()


func _begin_event() -> void:
	var info: Array = EVENT_INFO[event_id]
	var dur: float = info[3]
	if _cap.world_event:
		var d: Variant = world.call("start_event", event_id)
		if (d is float or d is int) and float(d) > 0.0:
			dur = float(d)
	event_state = "active"
	event_left = dur
	event_duration = dur
	_event_gold = 0
	_event_hits = 0
	if event_id == "rush":
		run.score_boost = 2.0
	run.events += 1
	Progress.track("event")
	hud.event_active(info[0], info[2], dur)
	if event_id == "chaser":
		Audio.play_sfx("chaser" if Audio.has_sfx("chaser") else "warning", 1.0, -2.0)
		camera.add_trauma(0.3)
	_react("nervous" if event_id == "chaser" or event_id == "gauntlet" else "celebrate")


func _finish_event(escaped: bool) -> void:
	if event_state != "active":
		return
	var id := event_id
	if _cap.world_end_event:
		world.call("end_event")
	run.score_boost = 1.0
	event_state = "idle"
	event_id = ""
	event_left = 0.0
	_last_event = id
	_next_event_t = float(run.time) + Tuning.EVENT_INTERVAL * _event_rng.randf_range(0.8, 1.2)
	hud.event_end()
	match id:
		"chaser":
			if escaped:
				run.bonus_coins += 15
				hud.banner("ESCAPED!", "+15 coins", Art.C_MINT, "best")
				Audio.play_sfx("reward")
				_react("relief")
		"gauntlet":
			if _event_hits == 0 and state == "running":
				run.bonus_coins += 20
				hud.banner("GAUNTLET CLEAR!", "+20 coins", Color("9b6bff"), "best")
				Audio.play_sfx("reward")
				fx.celebrate(Vector2(view.x * 0.5, view.y * 0.35), 2)
				_react("celebrate")
		"droplet_rain":
			hud.banner("NICE!", "", Art.C_SKY, "milestone")


# ====================================================================== feel helpers

func slowmo(scale: float, real_seconds: float) -> void:
	_slow_scale = minf(scale, _slow_scale) if _slow_left > 0.0 else scale
	_slow_left = maxf(_slow_left, real_seconds)


func _update_time_scale(rdt: float) -> void:
	var target := 1.0
	if _slow_left > 0.0:
		_slow_left -= rdt
		target = _slow_scale
		if _slow_left <= 0.0:
			_slow_scale = 1.0
	var ts := Engine.time_scale
	if ts == 1.0 and target == 1.0:
		return
	ts = lerpf(ts, target, 1.0 - exp(-rdt * (20.0 if target < ts else 7.0)))
	if absf(ts - target) < 0.01:
		ts = target
	Engine.time_scale = ts
	overlay.set_slowmo(clampf((1.0 - ts) / (1.0 - Tuning.SLOWMO_SCALE), 0.0, 1.0))


func _combo_pitch(combo: int) -> float:
	if Audio.has_method("combo_pitch"):
		return float(Audio.call("combo_pitch", combo - 2))
	var i := clampi(combo - 2, 0, COMBO_SCALE.size() - 1)
	return pow(2.0, float(COMBO_SCALE[i]) / 12.0)


func _react(kind: String) -> void:
	if not _cap.get("blob_react", false):
		return
	for bl in player.get_blobs():
		(bl as Blob).call("react", kind)


# ====================================================================== events

func _on_first_input() -> void:
	if state != "ready":
		return
	state = "running"
	tutorial.hide_drag_hint()
	Audio.play_sfx("go", 1.0, -4.0)
	if mode == "daily" and modifier != "none":
		var info: Dictionary = GameData.modifier_info(modifier)
		var nm := str(daily.get("modifier_name", ""))
		if nm == "":
			nm = str(info.get("name", modifier.capitalize()))
		hud.hint(nm + "!", "star", Art.C_GRAPE)


func _on_collected(kind: String, pos: Vector2, color: Color, blob: Blob) -> void:
	if state != "running" and state != "ready":
		return
	var res: Dictionary = run.add_droplet(kind, player.is_split())
	var rare := kind == "rare"
	match kind:
		"rare":
			Audio.play_sfx("collect_rare")
			Audio.haptic("light")
			Progress.track("rare")
			if event_state == "active" and event_id == "chaser":
				_event_gold += 1
				fx.float_text(pos + Vector2(0, -80), "%d/3" % _event_gold, Art.C_GOLD, 40, 0.9)
				if _event_gold >= 3:
					_finish_event(true)
		"multi":
			Audio.play_sfx("collect_multi")
			Audio.haptic("light")
			Progress.track("multi")
			hud.banner("2X BOOST!", "Double points for 8 s", Color("ff5cc8"), "combo")
		"heart":
			Audio.play_sfx("collect_heart")
			Audio.haptic("light")
			Progress.track("heart")
		_:
			Audio.play_sfx("collect", 1.0, -3.0)
			Audio.haptic("tick")
	Progress.track("droplet")
	Progress.track("combo", int(res.combo))
	if int(res.combo) >= 2:
		Audio.play_sfx("combo", _combo_pitch(int(res.combo)), -8.0, 0.0)
	fx.collect_effect(effect_id, pos, color, rare)
	var pts_col := color.lightened(0.35)
	if run.fever_active():
		pts_col = Art.C_GOLD.lightened(0.3)
	fx.float_text(pos + Vector2(0, -34), "+%d" % int(res.points), pts_col, 46 if rare else 34, 0.85)
	if is_instance_valid(blob):
		blob.gulp(1.6 if rare else 1.0)
		player.flash_expression("happy", 0.45, blob)
	hud.pop_score()
	hud.energy_gain(float(res.energy))
	if bool(res.healed):
		hud.flash_heart_gain()
		fx.float_text(pos + Vector2(0, -80), "+1 HEART", Art.C_HEART.lightened(0.3), 38, 1.0)
		overlay.flash(Color(1.0, 0.4, 0.6, 0.22), 0.25)
		_last_hp_warned = int(run.hp) <= 1
	if bool(res.mult_up):
		var m := float(res.mult)
		var mt := "x%d" % int(m) if is_equal_approx(m, floorf(m)) else "x%.1f" % m
		fx.float_text(pos + Vector2(0, -90), mt + "!", Art.C_LEMON, 52, 1.0)
	var ms := int(res.milestone)
	if ms > 0:
		_combo_milestone(ms)
	if bool(res.get("fever_full", false)):
		start_fever()


func _combo_milestone(v: int) -> void:
	var lvl := 1
	if v >= 100:
		lvl = 4
	elif v >= 50:
		lvl = 3
	elif v >= 25:
		lvl = 2
	var cols: Array[Color] = [Art.C_SKY, Art.C_CORAL, Art.C_PINK, Art.C_GRAPE]
	hud.banner("COMBO %d!" % v, "x%.1f multiplier" % float(run.multiplier()), cols[lvl - 1], "combo")
	fx.celebrate(player.center(), lvl)
	Audio.play_sfx("combo_big")
	Audio.haptic("medium")
	camera.punch(0.025 + 0.01 * lvl)
	player.flash_expression("excited", 0.9)
	overlay.flash(Color(1.0, 0.95, 0.6, 0.18 + 0.04 * lvl), 0.3)
	_react("celebrate")
	if v >= 25:
		slowmo(Tuning.SLOWMO_SCALE, Tuning.SLOWMO_TIME)


func _on_pattern_started(pattern_id: String, first_time: bool, hint: String) -> void:
	if state != "running":
		return
	if first_time and float(run.time) > Tuning.GRACE_SECONDS and _new_banner_cd <= 0.0:
		var flag := "seen_pattern_" + pattern_id
		if not Save.get_flag(flag):
			Save.set_flag(flag, true)
			_new_banner_cd = 5.0
			hud.banner("NEW!", pattern_id.replace("_", " ").capitalize(), Art.C_PINK, "new")
			Audio.play_sfx("unlock", 1.1, -8.0)
	if hint != "":
		var h: Array = Tutorial.take_hint(hint)
		if not h.is_empty():
			hud.hint(h[0], h[1], h[2])
	if hint == "laser":
		Audio.play_sfx("warning", 1.0, -8.0)


func _on_impact(strength: float, pos: Vector2, normal: Vector2, blob: Blob) -> void:
	if state == "results":
		return
	var k := clampf((strength - 200.0) / 1400.0, 0.0, 1.0)
	Audio.play_sfx("squish", 1.15 - 0.3 * k, lerpf(-18.0, -1.0, k))
	if pos.x < 10.0 or pos.x > view.x - 10.0:
		Audio.play_sfx("wall", 1.0, lerpf(-18.0, -5.0, k))
	if k > 0.12:
		fx.splash(pos, normal, blob.get_base_color(), 0.35 + k)
	camera.add_trauma(0.05 + 0.25 * k * k)
	if k > 0.5:
		Audio.haptic("light")
	# environmental reaction: the jelly we hit wobbles
	var o: Object = cw.solid_at(pos, 8.0)
	if o != null and is_instance_valid(o) and o.has_method("bump"):
		o.call("bump", pos, clampf(strength / 1400.0, 0.1, 1.0))
	# fever / dash: breakables shatter on contact
	if o != null and (run.fever_active() or _dashing() or _pw_smashes()) and _is_breakable(o) and state == "running":   # v1.2 powerups: giant
		_smash(o, pos, blob)


func _on_squeeze_changed(on: bool) -> void:
	if state != "running" and state != "ready":
		return
	Audio.play_sfx("squeeze" if on else "unsqueeze", 1.0, -4.0)
	if not on:
		_try_dash()


func _on_split_requested() -> void:
	if state != "running" and state != "ready":
		return
	if player.is_split():
		player.request_merge()
		return
	if player.state == "presplit":
		return
	if not run.can_split() or not player.can_split():
		Audio.play_sfx("error", 1.0, -6.0)
		fx.float_text(player.center() + Vector2(0, -90), "Need energy!" if not run.can_split() else "Recharging...", Color.WHITE, 30, 0.8)
		return
	run.energy = float(run.energy) - float(run.split_cost)
	run.splits += 1
	player.begin_split()
	Audio.play_sfx("split")
	Audio.haptic("medium")
	Progress.track("split")


func _on_split_spawned(pos: Vector2) -> void:
	var col: Color = player.a.get_base_color()
	fx.splash(pos, Vector2.LEFT, col, 0.9)
	fx.splash(pos, Vector2.RIGHT, col, 0.9)
	fx.burst(pos, col.lightened(0.25), _qn(16), 300.0, 8.0, "circle", 300.0, 0.5)
	camera.add_trauma(0.2)
	Audio.play_sfx("whoosh", 1.0, -6.0)
	if run.fever_active() and _cap.blob_fever:
		player.b.call("set_fever", true)


func _on_merged(pos: Vector2) -> void:
	run.merges += 1
	Audio.play_sfx("merge")
	Audio.haptic("medium")
	Progress.track("merge")
	var col: Color = player.a.get_base_color()
	fx.ring(pos, col.lightened(0.4), 100.0, 8.0, 0.4)
	fx.burst(pos, col.lightened(0.2), _qn(12), 240.0, 7.0, "circle", 200.0, 0.45)
	camera.add_trauma(0.12)
	if run.fever_active() and _cap.blob_fever:
		player.a.call("set_fever", true)


# ====================================================================== death & results

func _die() -> void:
	state = "dying"
	_death_t = 0.0
	input.enabled = false
	input.reset()
	var blobs: Array = player.get_blobs()
	for bl in blobs:
		var b := bl as Blob
		fx.death_explosion(b.center, b.get_base_color(), b.get_secondary_color())
	player.kill()
	trail.clear()
	hud.clear_banners()
	hud.event_end()
	tutorial.hide_drag_hint()
	if event_state == "active" and _cap.world_end_event:
		world.call("end_event")
	event_state = "idle"
	event_id = ""
	run.score_boost = 1.0
	if run.fever_active():
		run.fever_time = 0.0
		if _cap.audio_fever:
			Audio.call("set_fever", false)
		if _cap.bg_fever:
			background.call("set_fever", false)
	if _cap.ov_fever:
		overlay.call("set_fever", 0.0)
	_stop_charge_sfx()
	_pw_end()   # v1.2 powerups
	Audio.play_sfx("death")
	Audio.haptic("fail")
	camera.add_trauma(0.95)
	camera.punch(0.06)
	overlay.flash(Color(1, 1, 1, 0.75), 0.35)
	slowmo(0.25, 0.75)
	var d: Dictionary = run.to_run_dict()
	d.daily_objective_met = mode == "daily" and _objective_met()
	if adventure != null:   # v1.2 adventure: level result, stars, rewards (before end_run)
		adventure.decorate_run(d, false)
	var best_before := Save.best_score
	var lvl_before: Dictionary = {}
	if Progress.has_method("get_level_info"):
		lvl_before = Progress.call("get_level_info")
	end_result = Progress.end_run(d)
	end_result["_run"] = d
	end_result["_best_before"] = best_before
	if not lvl_before.is_empty():
		end_result["_level_before"] = lvl_before
	if Progress.has_method("get_level_info"):
		end_result["_level_after"] = Progress.call("get_level_info")


func _show_results() -> void:
	state = "results"
	_slow_left = 0.0
	Engine.time_scale = 1.0
	overlay.set_slowmo(0.0)
	hud.set_shown(false)
	var d: Dictionary = end_result.get("_run", run.to_run_dict())
	results.show_results(d, end_result, daily)
	if adventure == null:   # v1.2 adventure: the results panel plays level_complete / level_fail
		Audio.play_sfx("game_over")
	Audio.set_paused_filter(true)


func is_results_shown() -> bool:
	return state == "results"


# ====================================================================== pause / navigation

func _on_pause_requested() -> void:
	if pause_menu.is_open:
		resume()
	else:
		pause()


func pause() -> void:
	if state == "dying" or state == "results" or pause_menu.is_open:
		return
	_slow_left = 0.0
	Engine.time_scale = 1.0
	overlay.set_slowmo(0.0)
	_sq_hold = 0.0
	_stop_charge_sfx()
	input.reset()
	player.apply_input({"main": Vector2.ZERO, "left": Vector2.ZERO, "right": Vector2.ZERO, "dual": false,
		"active": false, "master_right": false, "began": false}, 0.0)
	get_tree().paused = true
	pause_menu.open("Score  " + Art.thousands(run.score()))
	Audio.set_paused_filter(true)
	Audio.play_sfx("ui_click")


func resume() -> void:
	if not pause_menu.is_open:
		return
	pause_menu.close()
	get_tree().paused = false
	input.reset()
	Audio.set_paused_filter(false)
	_q_last_us = Time.get_ticks_usec()


func is_paused() -> bool:
	return pause_menu.is_open


func restart() -> void:
	_leave()
	Router.goto("game", params)


func go_home() -> void:
	_leave()
	if mode == "adventure":   # v1.2 adventure
		Router.goto("world_map", {"focus": str(params.get("level_id", ""))})
		return
	Router.goto("menu")


## v1.2 adventure: difficulty driving scroll speed + generation (adventure: scripted per level).
func _difficulty() -> float:
	return adventure.difficulty() if adventure != null else float(run.level())


func _leave() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	_slow_left = 0.0
	Input.use_accumulated_input = _saved_accum
	Audio.set_paused_filter(false)
	if _cap.get("audio_fever", false):
		Audio.call("set_fever", false)


## Android back (forwarded by Router). Returns true when handled.
func on_back() -> bool:
	match state:
		"results":
			go_home()
		"dying":
			pass
		_:
			if pause_menu.is_open:
				resume()
			else:
				pause()
	return true


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		if is_inside_tree() and (state == "running" or state == "ready") and not pause_menu.is_open:
			pause()


## Average per-frame cost of the game's simulation pipeline (ms), for tests / profiling.
func perf_avg_ms() -> float:
	return 0.0 if _perf_frames == 0 else float(_perf_us) / float(_perf_frames) / 1000.0


## Average ms per frame of each pipeline section since the last reset (profiling).
func perf_breakdown() -> Dictionary:
	var out := {}
	var n := maxi(_perf_frames, 1)
	for k in _perf_sec:
		out[k] = snappedf(float(_perf_sec[k]) / float(n) / 1000.0, 0.001)
		_perf_sec[k] = 0
	return out


# ====================================================================== v1.2 powerups

func _pw_setup() -> void:
	powerups = Powerups.new()
	powerups.name = "Powerups"
	add_child(powerups)
	powerups.bind(self)
	pw_field = PowerupField.new()
	pw_field.name = "PowerupField"
	add_child(pw_field)
	move_child(pw_field, world.get_index() + 1)       # drawn right above the world, below the blob
	pw_field.setup(run_seed)
	pw_field.collected.connect(powerups.on_pickup)
	pw_hud = PowerupHud.new()
	pw_hud.name = "PowerupHud"
	hud.add_child(pw_hud)
	pw_hud.setup(powerups, hud)
	_cap["fx_magnet"] = fx.has_method("magnet_field")
	_cap["fx_shield"] = fx.has_method("shield_bubble")


func _pw_world_scale() -> float:
	return float(powerups.world_scale) if powerups != null else 1.0


func _pw_blocks_near_miss() -> bool:
	return powerups != null and bool(powerups.blocks_near_miss())


func _pw_smashes() -> bool:
	return powerups != null and bool(powerups.smashes_breakables())


## Situation for the weighted pickup choice (called only when a bubble spawns).
func _pw_ctx() -> Dictionary:
	return {"hp": int(run.hp), "max_hp": int(run.max_hp), "level": float(run.level()), "combo": int(run.combo),
		"droplets": droplets.active_count(), "event": event_id if event_state == "active" else "",
		"active": powerups.active_ids(), "fever": run.fever_active(),
		"scroll01": clampf(scroll_speed / Tuning.SCROLL_MAX, 0.0, 1.0)}


func _pw_update(dt: float, running: bool) -> void:
	if pw_field == null:
		return
	var blobs: Array = player.get_blobs() if running else []
	var spawning: bool = running and float(run.time) >= Tuning.POWERUP_FIRST
	pw_field.update_field(dt, scroll, float(run.time), blobs, _view_rect(), world, spawning, _pw_ctx)
	if running:
		powerups.update(dt)
	# fallback auras when the FX layer has no power-up visuals
	var au: Array = pw_field.auras
	au.clear()
	if running and powerups.is_active("magnet") and not _cap.get("fx_magnet", false):
		var fa := 0.4 if (powerups.is_ending("magnet") and fmod(powerups.time_left("magnet"), 0.24) < 0.1) else 1.0
		for bl in blobs:
			au.append(["magnet", (bl as Blob).center, powerups.magnet_radius(), fa])
	if running and powerups.is_active("shield") and not _cap.get("fx_shield", false):
		var sa := 0.35 if (powerups.is_ending("shield") and fmod(powerups.time_left("shield"), 0.24) < 0.1) else 1.0
		for bl in blobs:
			au.append(["shield", (bl as Blob).center, (bl as Blob).radius * 1.45, sa])


func _pw_end() -> void:
	if powerups != null:
		powerups.end_all()
	if pw_field != null:
		pw_field.auras.clear()
	if pw_hud != null:
		pw_hud.call("clear")


## Test / profiler / screenshot hook: grant a power-up as if its bubble was collected.
func grant_powerup(id: String) -> void:
	if powerups != null:
		powerups.on_pickup(id, player.center(), player.a)
