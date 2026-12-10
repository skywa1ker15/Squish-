class_name Blob
extends Node2D
## Soft-body jelly blob: simulation + personality + rendering.
## Node stays at the origin of its parent (screen space); `points` are absolute screen coords.
##
## Simulation: `point_count` perimeter particles + one heavier centre particle.
##   - radial "shape" springs toward the (animated) rest shape, rotated by a clamped shape-matching angle,
##     edge springs, bending, area pressure; substepped semi-implicit Euler (sub-dt <= 1/120 s at any frame rate)
##   - drive: the target is followed by a critically-damped "anchor" (exact, dt independent) and the body tracks
##     anchor + knock-offset with a stiff PD -> crisp position response (~0.09 s for a 200 px move); the jelly lag
##     lives in the outline (front/back pull, rest-shape stretch, deformation spring), not in the position.
##     External impulses go into a soft "knock" offset so bounces / knockbacks read while driven.
##     Push force into a touched surface is limited (MAX_DRIVE_ACC) so the drive can't force the body through slots.
##   - personality: squash/stretch deformation spring (impacts, anticipation, landing), velocity stretch, dash,
##     charge, fever, danger, reactions and idle life (see react()).
## Rendering: ONE draw call per blob. The child "Body" canvas item submits a single triangle array (jelly shader)
## containing shadow, glow aura, shield halo, jelly body, outline, face and extras: atlas vertices are flagged by
## UV.x >= 2 and shaded as plain textured/coloured geometry by jelly.gdshader. The "Face" child only holds the
## face state/animation and writes into that batch.

const Art := preload("res://scripts/blob/blob_art.gd")
const FaceScript := preload("res://scripts/blob/blob_face.gd")
const BatchScript := preload("res://scripts/blob/blob_batch.gd")
const JellyShader := preload("res://assets/shaders/jelly.gdshader")

signal impact(strength: float, pos: Vector2, normal: Vector2)  ## notable collision (speed px/s) for sfx/fx
signal death_finished                                         ## after play_death() animation
signal dash_ended(pos: Vector2)                               ## the dash burst finished (blob re-anchored here)

const PATTERNS := ["solid", "gradient", "stripes", "dots", "stars", "swirl", "galaxy", "rainbow", "marble",
	"checker", "hearts", "lava", "glitter"]
const EXPRESSIONS := ["idle", "happy", "excited", "squint", "surprised", "hurt", "dizzy", "sleepy", "determined"]
const REACTIONS := ["near_miss", "nervous", "relief", "celebrate", "bored", "charge"]

# --- simulation constants (per unit mass, px & seconds) ---
const K_SHAPE := 620.0          ## radial vector spring stiffness
const C_SHAPE := 6.5            ## radial spring damping
const K_EDGE := 520.0           ## perimeter edge springs
const C_EDGE := 4.0
const K_PRESSURE := 820.0       ## area pressure
const K_BEND := 260.0           ## bending (Laplacian) stiffness: smooth silhouette, no ragged ripples
const C_BEND := 9.0             ## Laplacian velocity damping: kills high-frequency modes, keeps the big wobble
const CENTER_MASS := 3.0        ## centre particle mass (perimeter points have mass 1)
const K_DRIVE := 3000.0         ## driven: PD stiffness toward the anchor
const C_DRIVE := 105.0          ## driven: PD damping (critical for K_DRIVE)
const DRIVE_W := 44.0           ## anchor: critically-damped follow rate of the target (1/s)
const DRIVE_ACC_MAX := 110000.0 ## free-space drive acceleration cap
const FRONT_PULL := 0.5         ## extra drive weight on the points facing the drive acceleration
const BACK_PULL := 0.32         ## reduced drive weight on the trailing points
const DEF_ACC := 14000.0        ## acceleration budget of the front/back deformation pull
const MAX_DRIVE_ACC := 14000.0  ## max drive push into a touched surface (slot / wall / crusher)
const CONTACT_ACC_MAX := 30000.0 ## drive acceleration cap while touching a surface
const KNOCK_K := 100.0          ## knock offset spring (bounces / knockback while driven)
const KNOCK_C := 12.0
const DRAG_RELEASED := 1.6      ## released body drag (1/s)
const REL_DAMP := 1.4           ## damping of internal relative motion (1/s)
const MAX_ROT := 0.34           ## max shape rotation (rad)
const POINT_RADIUS := 2.5
const FRICTION := 0.16
const WALL_BOUNCE := 0.6
const IMPACT_MIN := 220.0
const IMPACT_COOLDOWN := 0.08
const SUBDIV := 3               ## Catmull-Rom subdivisions per perimeter segment
const DEATH_TIME := 0.7
const DQ_W := 17.0              ## squash/stretch deformation spring rate (rad/s)
const DQ_Z := 0.2               ## its damping ratio (low: jiggle overshoot)
const IDLE_AFTER := 2.0         ## idle personality starts after this long without being driven

var radius := Tuning.BLOB_RADIUS          ## rest radius
var skin_id := "classic"
var eye_id := "classic"
var points := PackedVector2Array()        ## perimeter, screen coords
var center := Vector2.ZERO                ## centroid (screen)
var velocity := Vector2.ZERO              ## average velocity px/s
var target := Vector2.ZERO                ## control target (screen)
var driven := false                       ## true while a finger drives it
var squeeze_input := false                ## desired squeeze state
var squeeze := 0.0                        ## smoothed 0..1
var expression := "idle"                  ## idle|happy|excited|squint|surprised|hurt|dizzy|sleepy|determined
var blink_invuln := false                 ## renderer flickers while true
var look_dir := Vector2.ZERO              ## pupils direction override (ZERO = auto from velocity)
var in_safe_zone := false                 ## renderer adds a soft shield glow
var dead := false

# --- extra public configuration ---
var point_count := Tuning.BLOB_POINTS     ## set before init_blob() (previews use fewer points)
var substeps := 0                         ## 0 = automatic (sub-dt <= 1/120 s); >0 = minimum count (sub-dt <= 1/115 s)
var top_margin_frac := Tuning.TOP_MARGIN_FRAC
var draw_shadow := true
var skin_data: Dictionary = {}            ## explicit skin override (see set_skin_data)
var squeeze_pop := true                   ## small upward elastic pop when squeeze is released
var floor_y := INF                        ## optional cheap floor plane (screen y), used by previews
var subdiv := SUBDIV                      ## Catmull-Rom subdivisions per segment (set before init_blob)
var idle_life := true                     ## idle personality (look around, bounce, yawn, wiggle) when undriven
var ghost_flicker := false                ## v1.2: ghost visuals flicker (power-up about to end)

# --- simulation state ---
var _vel := PackedVector2Array()
var _acc := PackedVector2Array()
var _ext := PackedVector2Array()          ## per-point field acceleration (per step)
var _ghost := PackedFloat32Array()        ## >0: point ignores solids (snag release), seconds left
var _dirs := PackedVector2Array()         ## unit rest directions
var _unit := PackedVector2Array()         ## unit rest shape (slightly "mochi": wider, flatter bottom)
var _rest := PackedVector2Array()         ## current rest offsets
var _cpos := Vector2.ZERO
var _cvel := Vector2.ZERO
var _cext := Vector2.ZERO
var _rot := 0.0
var _target_area := 1.0
var _sim_time := 0.0
var _bounds := Rect2(0, 0, 720, 1280)
var _top_y := 0.0
var _near: Array = []
var _bouncer_key := ""
var _impact_cd := 0.0
var _hit_speed := 0.0
var _hit_pos := Vector2.ZERO
var _hit_nrm := Vector2.UP
var _solids_off := false
var _cp := Vector2.ZERO
var _cv := Vector2.ZERO
var _was_squeezing := false
var _spawn_t := -1.0
var _death_t := -1.0
var _death_emitted := false
var _last_good := Vector2.ZERO
var _last_step_ms := 0
var _idle_cw: CollisionWorld = null
# drive
var _drive_on := false
var _anchor := Vector2.ZERO
var _anchor_v := Vector2.ZERO
var _knock := Vector2.ZERO
var _knock_v := Vector2.ZERO
var _tshift := Vector2.ZERO               ## target offset after a dash (until the game re-anchors its target)
var _cn := Vector2.ZERO                   ## contact normal sum of the last substep (limits the drive push)
var _ant_cd := 0.0
# deformation spring (squash > 0 along _dq_axis)
var _dq := 0.0
var _dqv := 0.0
var _dq_axis := Vector2.UP
var _stretch := 0.0                       ## smoothed velocity stretch
var _stretch_axis := Vector2.UP
# personality
var _danger := 0.0                        ## target from set_danger()
var _danger_s := 0.0
var _charge := 0.0
var _charge_s := 0.0
var _fever := false
var _fever_s := 0.0
var _dash_t := -1.0
var _dash_dir := Vector2.UP
var _dash_snap := 0.0                     ## post-dash snap-back window
var _react := ""
var _react_t := 0.0
var _react_dur := 0.0
var _undriven := 0.0
var _idle_act := ""
var _idle_act_t := 0.0
var _idle_cd := 1.0
var _hop_t := -1.0
var _hop_dur := 0.3
var _hop_h := 0.0
var _hops_left := 0
var _hop_off := 0.0
var _shiver := 0.0
var _wiggle := 0.0
var _rng := RandomNumberGenerator.new()
# v1.2 power-up states
var _base_radius := Tuning.BLOB_RADIUS    ## rest radius before the size multiplier (radius = base * _size_s)
var _size_mult := 1.0                     ## target size multiplier (set_size_mult)
var _size_s := 1.0                        ## animated multiplier (springy, slight overshoot)
var _size_v := 0.0
var _ghost_mode := false                  ## set_ghost(): ignores solids, translucent shimmer
var _ghost_s := 0.0
var _pw_shield := false                   ## set_shield(): power-up shield halo

# --- presentation state ---
var _base_expr := "idle"
var _expr_timer := 0.0
var _flash := 0.0
var _shield := 0.0
var _anim_time := 0.0
var _render_alpha := 1.0
var _time_offset := 0.0
var _base_col := Color("ff7eb6")
var _sec_col := Color("ffd1e6")
var _glow := 0.0
var _outline_col := Color("a8346a")
var _outline_drawn := Color(0, 0, 0, 0)
var _mat: ShaderMaterial
var _body: Node2D
var _face: FaceScript
var _batch: BatchScript
var _render_off := Vector2.ZERO

# --- render mesh ---
var _outline := PackedVector2Array()      ## smoothed outline, local coords (incl. render offset)
var _onrm := PackedVector2Array()         ## outline normals
var _cr_w := PackedFloat32Array()         ## Catmull-Rom weights, 4 per subdivision
var _body_uv := PackedVector2Array()
var _v_shadow := 0
var _v_glow := 0
var _v_shield := 0
var _v_body := 0
var _v_line := 0
var _glow_live := true
var _shield_live := true


func _init() -> void:
	_rng.randomize()
	_time_offset = randf() * 100.0
	_mat = ShaderMaterial.new()
	_mat.shader = JellyShader
	_body = Node2D.new()
	_body.name = "Body"
	_body.material = _mat
	_body.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_body.draw.connect(_draw_body)
	add_child(_body)
	_face = FaceScript.new()
	_face.name = "Face"
	add_child(_face)
	_batch = BatchScript.new(Vector2(2.0, 0.0))
	_alloc()
	_apply_skin()
	teleport(Vector2.ZERO)


func _ready() -> void:
	_apply_skin()


func init_blob(pos: Vector2, p_radius: float, p_skin: String, p_eyes: String) -> void:
	_base_radius = maxf(p_radius, 4.0)
	radius = _base_radius * _size_s       # the power-up size multiplier survives split / merge / respawn
	skin_id = p_skin
	eye_id = p_eyes
	skin_data = {}
	dead = false
	_death_t = -1.0
	_death_emitted = false
	_spawn_t = -1.0
	squeeze = 0.0
	squeeze_input = false
	_dash_t = -1.0
	_dash_snap = 0.0
	_dq = 0.0
	_dqv = 0.0
	_hop_t = -1.0
	_hops_left = 0
	_react = ""
	_alloc()
	_apply_skin()
	teleport(pos)


func set_skin(p_skin: String, p_eyes: String) -> void:
	skin_id = p_skin
	eye_id = p_eyes
	skin_data = {}
	_apply_skin()


## Explicit skin dictionary (keys: base, secondary, pattern, gloss, translucency, glow) — overrides GameData.
func set_skin_data(d: Dictionary) -> void:
	skin_data = d.duplicate()
	_apply_skin()


func set_eyes(p_eyes: String) -> void:
	eye_id = p_eyes
	_face.eye_style = p_eyes


func get_base_color() -> Color:
	return _base_col


func get_secondary_color() -> Color:
	return _sec_col


func set_target(p: Vector2) -> void:
	if _tshift != Vector2.ZERO:
		# after a dash the body was re-anchored: keep the offset until the caller re-bases its own target
		# (a target closer to the body than the shifted one means it already did)
		if p.distance_squared_to(center) < (p + _tshift).distance_squared_to(center):
			_tshift = Vector2.ZERO
	target = p
	driven = true


func release() -> void:
	driven = false


# ---------------------------------------------------------------- personality API

## Short reaction: near_miss | nervous | relief | celebrate | bored | charge.
func react(kind: String) -> void:
	if dead or not REACTIONS.has(kind):
		return
	_react = kind
	_react_t = 0.0
	match kind:
		"near_miss":
			_react_dur = 0.8
			_shiver = maxf(_shiver, 1.0)
			_squash(Vector2.UP, -0.12)
		"nervous":
			_react_dur = 1.2
			_shiver = maxf(_shiver, 0.6)
		"relief":
			_react_dur = 1.0
			_squash(Vector2.UP, 0.2)
		"celebrate":
			_react_dur = 1.15
			_start_hop(radius * 0.42, 0.3, 2)
		"bored":
			_react_dur = 1.7
			_squash(Vector2.UP, 0.1)
		"charge":
			_react_dur = 0.5
			_squash(Vector2.UP, 0.16)
	_face.on_react(kind)


## Dash charge visuals 0..1: body compresses, quivers and a glowing core builds up.
func set_charge(v: float) -> void:
	_charge = clampf(v, 0.0, 1.0)


## Instant velocity burst along dir (DASH_SPEED for DASH_TIME), long stretch, then a snap-back wobble.
func dash(dir: Vector2) -> void:
	if dead:
		return
	if dir.length_squared() < 0.0001 or not dir.is_finite():
		dir = Vector2.UP
	dir = dir.normalized()
	_dash_dir = dir
	_dash_t = 0.0
	_dash_snap = 0.0
	_charge = 0.0
	var v := dir * Tuning.DASH_SPEED
	for i in point_count:
		var d := _vel[i] - velocity
		_vel[i] = v + d * 0.3
	_cvel = v
	velocity = v
	_knock = Vector2.ZERO
	_knock_v = Vector2.ZERO
	_squash(dir, -0.18)
	_face.on_react("dash")


func is_dashing() -> bool:
	return _dash_t >= 0.0


## Fever: golden glossy shimmer, slightly bigger body, confident grin.
func set_fever(on: bool) -> void:
	if on and not _fever:
		_squash(Vector2.UP, 0.22)
	_fever = on


## Hazard proximity 0 (safe) .. 1 (touching): eyes widen / brows worry gradually.
func set_danger(d01: float) -> void:
	_danger = clampf(d01, 0.0, 1.0) if is_finite(d01) else 0.0


## v1.2 power-ups: body size multiplier (giant = 1.6). Animated with a springy overshoot; `radius` (used for
## collisions, pickups and the face) follows the animated size, so the rest shape and its collision outline
## always agree. Persists across split / merge / respawn until set back to 1.0.
func set_size_mult(m: float, punch: bool = true) -> void:
	m = clampf(m, 0.3, 3.0) if is_finite(m) else 1.0
	if absf(m - _size_mult) < 0.001:
		return
	if punch and not dead:
		_squash(Vector2.UP, 0.2 if m > _size_mult else -0.16)
		_radial_kick(70.0 if m > _size_mult else -50.0)
	_size_mult = m


func get_size_mult() -> float:
	return _size_mult


## v1.2 power-ups: ghost mode passes through solids (playfield bounds still apply), translucent + shimmer.
func set_ghost(on: bool) -> void:
	_ghost_mode = on
	if not on:
		ghost_flicker = false


func is_ghost() -> bool:
	return _ghost_mode


## v1.2 power-ups: soft shield halo while a shield power-up is held (the bubble FX itself is FxLayer's).
func set_shield(on: bool) -> void:
	_pw_shield = on


## Fraction (0..1) of perimeter points (and the centre) inside solids of cw -- e.g. before ghost mode ends.
func solid_overlap(cw: CollisionWorld) -> float:
	if cw == null or cw.solids.is_empty():
		return 0.0
	var inside := 0
	var n := point_count
	for i in n + 1:
		var p := center if i == n else points[i]
		for s in cw.solids:
			if (s.rect as Rect2).has_point(p) and Geo.sdf(p, s.shape) < 0.0:
				inside += 1
				break
	return float(inside) / float(n + 1)


## Springy size animation (radius = base radius * animated multiplier). Only touches `radius` while a multiplier
## is set or still settling, so callers that set `radius` directly keep working.
func _update_size(dt: float) -> void:
	if _size_mult == 1.0 and _size_s == 1.0 and _size_v == 0.0:
		return
	var w := 13.0
	var k := clampi(ceili(dt * 120.0), 1, 6)
	var h := dt / float(k)
	for i in k:
		_size_v += ((_size_mult - _size_s) * w * w - _size_v * 2.0 * 0.42 * w) * h
		_size_s += _size_v * h
	if absf(_size_s - _size_mult) < 0.0015 and absf(_size_v) < 0.01:
		_size_s = _size_mult
		_size_v = 0.0
	_size_s = clampf(_size_s, 0.2, 3.5)
	radius = _base_radius * _size_s


# ---------------------------------------------------------------- simulation

func _alloc() -> void:
	var n := maxi(point_count, 6)
	point_count = n
	points.resize(n)
	_vel.resize(n)
	_acc.resize(n)
	_ext.resize(n)
	_ghost.resize(n)
	_ghost.fill(0.0)
	_dirs.resize(n)
	_unit.resize(n)
	_rest.resize(n)
	for i in n:
		var a := -PI * 0.5 + TAU * float(i) / float(n)
		var d := Vector2(cos(a), sin(a))
		_dirs[i] = d
		var low := maxf(d.y, 0.0)
		_unit[i] = Vector2(d.x * (1.04 + 0.05 * low), d.y * (0.97 - 0.08 * low))
		_ext[i] = Vector2.ZERO
	_build_mesh_topology()
	_update_rest(0.0)


## Simulate dt seconds (internally substepped) against cw.solids / cw.bouncers / cw.fields / cw.bounds.
## Safe at any frame rate (dt is clamped to 1/20 s; sub-steps keep sub-dt <= 1/120 s).
func step(dt: float, cw: CollisionWorld) -> void:
	if dt <= 0.0 or not is_finite(dt):
		return
	dt = minf(dt, 1.0 / 30.0)
	_last_step_ms = Time.get_ticks_msec()
	_sim_time += dt
	if _spawn_t >= 0.0:
		_spawn_t += dt
		if _spawn_t > 1.5:
			_spawn_t = -1.0
	if _death_t >= 0.0:
		_death_t += dt
	_impact_cd = maxf(0.0, _impact_cd - dt)
	_ant_cd = maxf(0.0, _ant_cd - dt)

	var n := clampi(ceili(dt * 120.0 - 0.01), 1, 6)
	if substeps > 0:
		n = clampi(ceili(dt * 115.0 - 0.01), substeps, 6)
	var h := dt / float(n)
	_update_size(dt)
	_ghost_s = move_toward(_ghost_s, 1.0 if (_ghost_mode and not dead) else 0.0, dt * 5.0)
	_personality(dt, n, h)
	_update_rest(dt)

	if cw != null:
		_bounds = cw.bounds
	_top_y = _bounds.position.y + _bounds.size.y * top_margin_frac
	_gather(cw, dt)

	var on := driven and not dead and _dash_t < 0.0
	if on and not _drive_on:
		_anchor = center
		_anchor_v = velocity
		_knock = Vector2.ZERO
		_knock_v = Vector2.ZERO
	_drive_on = on
	_hit_speed = 0.0
	for s in n:
		_substep(h)

	_post_step(cw)


## Timers of the personality layer (dash, reactions, idle life, hops, deformation spring).
func _personality(dt: float, n: int, h: float) -> void:
	# deformation spring (semi-implicit, sub-stepped like the body)
	var w2 := DQ_W * DQ_W
	var cz := 2.0 * DQ_Z * DQ_W
	for k in n:
		_dqv += (-_dq * w2 - _dqv * cz) * h
		_dq += _dqv * h
	_dq = clampf(_dq, -0.32, 0.32)
	var spd := velocity.length()
	var want := clampf((spd - 260.0) / 2100.0, 0.0, 1.0)
	_stretch += (want - _stretch) * (1.0 - exp(-dt * 14.0))
	if spd > 60.0:
		_stretch_axis = _stretch_axis.lerp(velocity / spd, 1.0 - exp(-dt * 20.0)).normalized()
	_danger_s += (_danger - _danger_s) * (1.0 - exp(-dt * 6.0))
	_charge_s += (_charge - _charge_s) * (1.0 - exp(-dt * 12.0))
	_fever_s = move_toward(_fever_s, 1.0 if (_fever and not dead) else 0.0, dt * 2.5)
	_shiver = maxf(0.0, _shiver - dt * 3.2)
	if _react != "":
		_react_t += dt
		if _react_t >= _react_dur:
			_react = ""
	# dash
	if _dash_t >= 0.0:
		_dash_t += dt
		if _dash_t >= Tuning.DASH_TIME or dead:
			_dash_t = -1.0
			_dash_snap = 0.35
			for i in point_count:
				_vel[i] *= 0.3
			_cvel *= 0.3
			velocity *= 0.3
			_squash(_dash_dir, 0.3)
			_anchor = center
			_anchor_v = velocity
			_tshift = center - target
			_drive_on = false
			dash_ended.emit(center)
	_dash_snap = maxf(0.0, _dash_snap - dt)
	# hops (visual: the body lifts off its shadow)
	if _hop_t >= 0.0:
		_hop_t += dt
		var pre := 0.07
		if _hop_t < pre:
			_hop_off = 0.0
		else:
			var u := (_hop_t - pre) / _hop_dur
			if u >= 1.0:
				_hop_off = 0.0
				_squash(Vector2.UP, 0.14 + _hop_h / radius * 0.12)
				_hops_left -= 1
				if _hops_left > 0:
					_hop_t = 0.0
					_squash(Vector2.UP, 0.12)
				else:
					_hop_t = -1.0
			else:
				_hop_off = -4.0 * _hop_h * u * (1.0 - u)
				if _hop_t - dt < pre:
					_squash(Vector2.UP, -0.2)
	else:
		_hop_off = 0.0
	_wiggle = maxf(0.0, _wiggle - dt)
	# idle life
	if driven or dead or _dash_t >= 0.0 or not idle_life:
		_undriven = 0.0
		_idle_act = ""
		_idle_cd = _rng.randf_range(0.4, 1.4)
		return
	_undriven += dt
	if _idle_act != "":
		_idle_act_t += dt
		var dur := 1.7 if _idle_act == "yawn" else 0.9
		if _idle_act_t >= dur:
			_idle_act = ""
	if _undriven < IDLE_AFTER or _idle_act != "" or _hop_t >= 0.0:
		return
	_idle_cd -= dt
	if _idle_cd > 0.0:
		return
	_idle_cd = _rng.randf_range(1.6, 3.6)
	var r := _rng.randf()
	if _undriven > 7.0 and r < 0.22:
		_idle_act = "yawn"
		_squash(Vector2.UP, -0.1)
	elif r < 0.5:
		_idle_act = "bounce"
		_start_hop(radius * _rng.randf_range(0.18, 0.3), 0.24, 1 + int(_rng.randf() < 0.4))
	elif r < 0.75:
		_idle_act = "wiggle"
		_wiggle = 0.8
	else:
		_idle_act = "look"
	_idle_act_t = 0.0
	_face.on_idle(_idle_act)


func _start_hop(height: float, dur: float, count: int) -> void:
	_hop_h = height
	_hop_dur = dur
	_hops_left = count
	_hop_t = 0.0
	_squash(Vector2.UP, 0.16)


## Kick the squash/stretch deformation spring. amount > 0 squashes along axis, < 0 stretches.
func _squash(axis: Vector2, amount: float) -> void:
	if axis.length_squared() < 0.0001 or not axis.is_finite():
		return
	axis = axis.normalized()
	# adopt the new axis unless the current jiggle is stronger; then project (squash along the perpendicular
	# axis == stretch along the current one)
	var energy := absf(_dq) + absf(_dqv) / DQ_W
	if energy < absf(amount) * 0.8:
		_dq_axis = axis
	else:
		var dp := _dq_axis.dot(axis)
		amount *= 2.0 * dp * dp - 1.0
	_dqv += amount * DQ_W * 1.25


static func _axis_scale(u: Vector2, a: float, p: float) -> Transform2D:
	var v := Vector2(-u.y, u.x)
	var xa := Vector2(1.0, 0.0) + u * (u.x * (a - 1.0)) + v * (v.x * (p - 1.0))
	var ya := Vector2(0.0, 1.0) + u * (u.y * (a - 1.0)) + v * (v.y * (p - 1.0))
	return Transform2D(xa, ya, Vector2.ZERO)


func _update_rest(dt: float) -> void:
	var tgt := 1.0 if (squeeze_input and not dead) else 0.0
	var prev := squeeze
	if dt > 0.0:
		squeeze += (tgt - squeeze) * (1.0 - exp(-dt * 12.0))
		if absf(squeeze - tgt) < 0.003:
			squeeze = tgt
	if dt > 0.0 and _was_squeezing and not squeeze_input and prev > 0.45 and squeeze_pop and not dead and _dash_t < 0.0:
		apply_impulse(Vector2(0, -150.0 * prev))
		_radial_kick(60.0 * prev)
	_was_squeezing = squeeze_input
	var s := squeeze * squeeze * (3.0 - 2.0 * squeeze)
	var free := 1.0 - s
	var sx := lerpf(1.0, Tuning.SQUEEZE_X, s)
	var sy := lerpf(1.0, Tuning.SQUEEZE_Y, s)
	var br := 0.0 if dead else sin(_sim_time * 2.3) * 0.022 * free
	var an := _anim_factors()
	sx *= (1.0 + br) * an.x * an.y
	sy *= (1.0 - br * 0.8) * an.x * an.z
	# fever: a bit bigger; charge: compressed (wider only when not squeezed)
	var big := 1.0 + 0.07 * _fever_s
	var ch := _charge_s
	sx *= big * (1.0 + 0.1 * ch * free)
	sy *= big * (1.0 - 0.18 * ch)
	# yawn: tall stretch; bored: sag
	if _idle_act == "yawn":
		var yk := sin(clampf(_idle_act_t / 1.7, 0.0, 1.0) * PI)
		sy *= 1.0 + 0.1 * yk * free
		sx *= 1.0 - 0.05 * yk * free
	if _react == "bored":
		var bk := sin(clampf(_react_t / _react_dur, 0.0, 1.0) * PI)
		sx *= 1.0 + 0.06 * bk * free
		sy *= 1.0 - 0.07 * bk
	# deformation matrix (world frame): velocity stretch, dash stretch, squash spring, wiggle
	var m := Transform2D.IDENTITY
	var deform := false
	var st := _stretch * 0.17 * free
	if _dash_t >= 0.0:
		var dk := minf(_dash_t / 0.05, 1.0)
		m = _axis_scale(_dash_dir, 1.0 + 0.42 * dk * (0.4 + 0.6 * free), 1.0 / (1.0 + 0.3 * dk))
		deform = true
	elif st > 0.004:
		m = _axis_scale(_stretch_axis, 1.0 + st, 1.0 / (1.0 + st))
		deform = true
	if absf(_dq) > 0.002:
		var q := _dq * (0.35 + 0.65 * free)
		m = _axis_scale(_dq_axis, 1.0 - q, 1.0 + q * 0.85) * m
		deform = true
	if _wiggle > 0.0:
		var wk := sin(_wiggle / 0.8 * PI) * sin(_sim_time * 26.0) * 0.09 * free
		m = _axis_scale(Vector2.RIGHT, 1.0 + wk, 1.0 - wk) * m
		deform = true
	if deform and absf(_rot) > 0.0001:
		# rest offsets are rotated by _rot in the solver: conjugate so the deformation stays in world frame
		m = Transform2D(-_rot, Vector2.ZERO) * m * Transform2D(_rot, Vector2.ZERO)
	var n := point_count
	var rx := radius * sx
	var ry := radius * sy
	var area := 0.0
	for i in n:
		var d := _unit[i] if free >= 1.0 else _dirs[i].lerp(_unit[i], free)
		var r := Vector2(d.x * rx, d.y * ry)
		if deform:
			r = m.basis_xform(r)
		_rest[i] = r
	var p := _rest[n - 1]
	for i in n:
		var q2 := _rest[i]
		area += p.x * q2.y - q2.x * p.y
		p = q2
	_target_area = maxf(area * 0.5, 1.0)


## (scale, x-stretch, y-stretch) from the spawn / death animations.
func _anim_factors() -> Vector3:
	var sc := 1.0
	var ax := 1.0
	var ay := 1.0
	if _spawn_t >= 0.0:
		var t := _spawn_t
		sc = 1.0 - 0.8 * exp(-7.0 * t) * cos(12.5 * t)
		var w := 0.2 * exp(-5.0 * t) * sin(15.0 * t)
		ax = 1.0 + w
		ay = 1.0 - w
	if _death_t >= 0.0:
		var t2 := _death_t
		if t2 < 0.4:
			var k := t2 / 0.4
			sc *= 1.0 + 0.34 * (1.0 - pow(1.0 - k, 3.0))
			var w2 := 0.07 * sin(t2 * 38.0) * k
			ax *= 1.0 + w2
			ay *= 1.0 - w2
		else:
			var k2 := clampf((t2 - 0.4) / (DEATH_TIME - 0.4), 0.0, 1.0)
			sc *= 1.34 * maxf(1.0 - k2 * k2 * 1.05, 0.02)
			ax *= 1.0 + 0.25 * k2
			ay *= 1.0 - 0.3 * k2
	return Vector3(sc, ax, ay)


func _gather(cw: CollisionWorld, dt: float) -> void:
	_near.clear()
	var n := point_count
	var had_ext := _cext != Vector2.ZERO
	_cext = Vector2.ZERO
	if cw == null:
		if had_ext:
			_ext.fill(Vector2.ZERO)
		return
	var mn := points[0]
	var mx := points[0]
	for i in n:
		var p := points[i]
		mn = mn.min(p)
		mx = mx.max(p)
	var box := Rect2(mn, mx - mn).grow(velocity.length() * dt + radius * 0.6 + 12.0)
	if not _ghost_mode:
		for s in cw.solids:
			var r: Rect2 = s.rect
			if r.intersects(box):
				_near.append(s)
	if not cw.fields.is_empty():
		for i in n:
			_ext[i] = cw.field_force(points[i])
		_cext = cw.field_force(_cpos)
		if _cext == Vector2.ZERO:
			_cext = Vector2(0.0, 0.0000001)
	elif had_ext:
		_ext.fill(Vector2.ZERO)


func _substep(h: float) -> void:
	var n := point_count
	var pts := points
	var vel := _vel
	var acc := _acc
	var rest := _rest
	var fn := float(n)

	# one pre-pass: centroid, mean velocity, shape-matching rotation sums, polygon area
	var c := Vector2.ZERO
	var va := Vector2.ZERO
	var num := 0.0
	var den := 0.0
	var area := 0.0
	var prev := pts[n - 1]
	var cp := _cpos
	for i in n:
		var p := pts[i]
		c += p
		va += vel[i]
		var d := p - cp
		var r := rest[i]
		num += r.x * d.y - r.y * d.x
		den += r.x * d.x + r.y * d.y
		area += prev.x * p.y - p.x * prev.y
		prev = p
	c /= fn
	va /= fn
	area *= 0.5
	# clamped rotation with a gentle upright pull
	_rot = clampf(atan2(num, den), -MAX_ROT, MAX_ROT) * 0.82
	var cs := cos(_rot)
	var sn := sin(_rot)
	var tense := squeeze * squeeze
	var k_shape := K_SHAPE * (1.0 + 1.2 * tense)
	var c_shape := C_SHAPE * (1.0 + 0.8 * tense)
	var deform := 1.0 - 0.65 * tense
	var press := K_PRESSURE * clampf((_target_area - area) / _target_area, -0.5, 1.2) * 0.5
	var cvel := _cvel
	var cnv := _cn
	_cn = Vector2.ZERO

	var cacc := Vector2.ZERO
	var has_ext := _cext != Vector2.ZERO
	var pim := pts[n - 1]
	var vim := vel[n - 1]
	var rim := rest[n - 1]
	var p := pts[0]
	var v := vel[0]
	var r0 := rest[0]
	if has_ext:
		for i in n:
			acc[i] = _ext[i]
	else:
		acc.fill(Vector2.ZERO)
	for i in n:
		var j := i + 1 if i + 1 < n else 0
		var pj := pts[j]
		var vj := vel[j]
		var rj := rest[j]
		var goal := cp + Vector2(r0.x * cs - r0.y * sn, r0.x * sn + r0.y * cs)
		var f := (goal - p) * k_shape + (cvel - v) * c_shape
		cacc -= f
		f += (pim + pj - p * 2.0 - (rim + rj - r0 * 2.0)) * K_BEND + (vim + vj - v * 2.0) * C_BEND
		var e := pj - p
		var el := e.length()
		var pf := Vector2(e.y, -e.x) * press
		if el > 0.0001:
			var ed := e / el
			var fs := (el - (rj - r0).length()) * K_EDGE + (vj - v).dot(ed) * C_EDGE
			var fe := ed * fs
			acc[i] += f + fe + pf
			acc[j] += pf - fe
		else:
			acc[i] += f + pf
			acc[j] += pf
		pim = p
		vim = v
		rim = r0
		p = pj
		v = vj
		r0 = rj
	cacc = cacc / CENTER_MASS + _cext

	if _drive_on:
		# anchor: exact critically-damped follow of the (shifted, clamped) target
		var tg := target + _tshift
		# keep the anchor (almost) a radius inside the playfield: the blob glides up to a wall and rests
		# against it with a gentle squish instead of slamming into it at full drive
		tg.x = clampf(tg.x, _bounds.position.x + radius * 0.95, _bounds.end.x - radius * 0.95)
		tg.y = clampf(tg.y, _top_y + radius * 0.95, maxf(floor_y - radius * 0.95, _top_y + radius))
		var x := _anchor - tg
		var ex := exp(-DRIVE_W * h)
		var kk := (_anchor_v + x * DRIVE_W) * h
		_anchor = tg + (x + kk) * ex
		_anchor_v = (_anchor_v - kk * DRIVE_W) * ex
		var asp := _anchor_v.length()
		var vcap := Tuning.MAX_BLOB_SPEED * 0.94
		if asp > vcap:
			_anchor_v *= vcap / asp
		# leash: while the body is blocked the anchor waits for it instead of running away (no violent
		# catch-up jolt when the obstacle clears)
		var dlt := _anchor - c
		var dl2 := dlt.length_squared()
		var lmax := radius * 1.5
		if dl2 > lmax * lmax:
			var dn := dlt / sqrt(dl2)
			_anchor = c + dn * lmax
			var exc := (_anchor_v - va).dot(dn)
			if exc > 0.0:
				_anchor_v -= dn * exc
		# knock offset (bounces / knockback) springs back to the finger
		_knock_v += (-_knock * KNOCK_K - _knock_v * KNOCK_C) * h
		_knock += _knock_v * h
		var ba := (_anchor + _knock - c) * K_DRIVE + (_anchor_v + _knock_v - va) * C_DRIVE
		var bl := ba.length()
		if bl > DRIVE_ACC_MAX:
			ba *= DRIVE_ACC_MAX / bl
			bl = DRIVE_ACC_MAX
		# limited push into touched surfaces
		var cnl := cnv.length()
		if cnl > 0.5:
			var cn := cnv / cnl
			var pr := -ba.dot(cn)
			if pr > MAX_DRIVE_ACC:
				ba += cn * (pr - MAX_DRIVE_ACC)
			# softer while touching things: slides along surfaces instead of tearing the jelly on them
			bl = ba.length()
			if bl > CONTACT_ACC_MAX:
				ba *= CONTACT_ACC_MAX / bl
				bl = CONTACT_ACC_MAX
		cacc += ba
		var vl := va.length()
		if bl > 1.0:
			var dir_t := ba / bl
			var dm := minf(bl, DEF_ACC) * deform
			var braking := vl > 30.0 and ba.dot(va) < 0.0
			var vdir := va / vl if vl > 0.001 else Vector2.ZERO
			var bamt := clampf(vl / 1100.0, 0.0, 1.0) * 0.28 * dm
			# per-point weights from the material direction rotated into the world (no sqrt per point)
			var unit := _unit
			var fw := dm * FRONT_PULL
			var bw := dm * BACK_PULL
			var dtl := Vector2(dir_t.x * cs + dir_t.y * sn, dir_t.y * cs - dir_t.x * sn)
			var vdl := Vector2(vdir.x * cs + vdir.y * sn, vdir.y * cs - vdir.x * sn)
			if braking:
				for i in n:
					acc[i] += ba + dir_t * (bamt * maxf(unit[i].dot(vdl), 0.0))
			else:
				for i in n:
					var k := unit[i].dot(dtl)
					acc[i] += ba + dir_t * (fw * k if k > 0.0 else bw * k)
		else:
			for i in n:
				acc[i] += ba
	elif _dash_t >= 0.0:
		# hold the burst speed along the dash direction (collisions can still stop it)
		var along := va.dot(_dash_dir)
		var dv := maxf(Tuning.DASH_SPEED - along, 0.0) * 40.0
		var side := va - _dash_dir * along
		var da := _dash_dir * dv - side * 10.0
		cacc += da
		for i in n:
			acc[i] += da

	var drag := exp(-DRAG_RELEASED * h) if (not _drive_on and _dash_t < 0.0) else 1.0
	var rel := exp(-REL_DAMP * h)
	var vmax := Tuning.MAX_BLOB_SPEED
	var vmax2 := vmax * vmax
	var left := _bounds.position.x + POINT_RADIUS
	var right := _bounds.end.x - POINT_RADIUS
	var top := _top_y + POINT_RADIUS
	var flo := floor_y - POINT_RADIUS
	var solids := not _near.is_empty()
	# integrate velocities; the speed cap applies to the body's mean velocity (plus a cap on the relative
	# velocity), so a lagging point can still catch up while the body travels at top speed
	var vsum := Vector2.ZERO
	for i in n:
		var v1 := va + (vel[i] + acc[i] * h - va) * rel
		v1 *= drag
		acc[i] = v1
		vsum += v1
	var vm := vsum / fn
	var vml2 := vm.length_squared()
	var vmc := vm
	if vml2 > vmax2:
		vmc = vm * (vmax / sqrt(vml2))
	var rmax := vmax * 0.6
	var rmax2 := rmax * rmax
	for i in n:
		var rv := acc[i] - vm
		var rl2 := rv.length_squared()
		if rl2 > rmax2:
			rv *= rmax / sqrt(rl2)
		var v2 := vmc + rv
		var p2 := pts[i] + v2 * h
		if solids:
			# snag release: a point caught on the far side of a thin solid tears free and snaps back
			if p2.distance_squared_to(cp) > rest[i].length_squared() * 2.9:
				_ghost[i] = 0.12
			if _ghost[i] > 0.0:
				_ghost[i] -= h
			else:
				_collide(p2, v2, POINT_RADIUS)
				p2 = _cp
				v2 = _cv
		# playfield bounds (inlined)
		if p2.x < left:
			p2.x = left
			_cn.x += 1.0
			if v2.x < 0.0:
				_wall_hit(-v2.x, p2, Vector2.RIGHT)
				v2.x = -v2.x * WALL_BOUNCE
				v2.y *= 1.0 - FRICTION * 0.5
		elif p2.x > right:
			p2.x = right
			_cn.x -= 1.0
			if v2.x > 0.0:
				_wall_hit(v2.x, p2, Vector2.LEFT)
				v2.x = -v2.x * WALL_BOUNCE
				v2.y *= 1.0 - FRICTION * 0.5
		if p2.y > flo:
			p2.y = flo
			_cn.y -= 1.0
			if v2.y > 0.0:
				_wall_hit(v2.y, p2, Vector2.UP)
				v2.y = -v2.y * 0.3
				v2.x *= 1.0 - FRICTION
		if p2.y < top:
			p2.y = top
			_cn.y += 1.0
			if v2.y < 0.0:
				_wall_hit(-v2.y, p2, Vector2.DOWN)
				v2.y = -v2.y * 0.3
		pts[i] = p2
		vel[i] = v2
	cvel = (cvel + cacc * h) * drag
	var csp := cvel.length_squared()
	if csp > vmax2:
		cvel *= vmax / sqrt(csp)
	var cp2 := cp + cvel * h
	if solids:
		var cn_keep := _cn
		_collide(cp2, cvel, 0.0)
		_cn = cn_keep
		cp2 = _cp
		cvel = _cv
	cp2.x = clampf(cp2.x, _bounds.position.x, _bounds.end.x)
	if cp2.y < _top_y:
		cp2.y = _top_y
		cvel.y = maxf(cvel.y, 0.0)
	if cp2.y > floor_y:
		cp2.y = floor_y
		cvel.y = minf(cvel.y, 0.0)
	_cpos = cp2
	_cvel = cvel
	points = pts
	_vel = vel
	_acc = acc


## Resolves one particle against nearby solids. Result in _cp / _cv.
func _collide(p: Vector2, v: Vector2, pr: float) -> void:
	for s in _near:
		var rect: Rect2 = s.rect
		if p.x < rect.position.x - pr or p.y < rect.position.y - pr or p.x > rect.end.x + pr or p.y > rect.end.y + pr:
			continue
		var shape: Dictionary = s.shape
		var d := Geo.sdf(p, shape)
		if d < pr:
			var nrm := Geo.normal(p, shape)
			p += nrm * (pr - d)
			_cn += nrm
			var sv: Vector2 = s.vel
			var rv := v - sv
			var vn := rv.dot(nrm)
			if vn < 0.0:
				if -vn > _hit_speed:
					_hit_speed = -vn
					_hit_pos = p
					_hit_nrm = nrm
				var vt := rv - nrm * vn
				var b: float = s.bounce
				rv = vt * (1.0 - FRICTION) - nrm * (vn * b * 0.85)
				v = sv + rv
	_cp = p
	_cv = v


func _wall_hit(speed: float, p: Vector2, nrm: Vector2) -> void:
	if speed > _hit_speed:
		_hit_speed = speed
		_hit_pos = p
		_hit_nrm = nrm


func _post_step(cw: CollisionWorld) -> void:
	var n := point_count
	var pts := points
	var vel := _vel
	var c := Vector2.ZERO
	var va := Vector2.ZERO
	var far := 0.0
	var area := 0.0
	var prev := pts[n - 1]
	for i in n:
		var p := pts[i]
		c += p
		va += vel[i]
		area += prev.x * p.y - p.x * prev.y
		prev = p
	c /= float(n)
	va /= float(n)
	for i in n:
		far = maxf(far, pts[i].distance_squared_to(c))
	# safety: NaN / exploded / inverted shape -> rebuild around the last good centre
	if not c.is_finite() or not va.is_finite() or not _cpos.is_finite():
		_reform(_last_good, Vector2.ZERO)
		return
	if far > radius * radius * 12.96 or absf(area) * 0.5 < _target_area * 0.05:
		_reform(c, va)
		return
	center = c
	velocity = va
	_last_good = c

	# bouncers: one impulse per contact
	if cw != null and not cw.bouncers.is_empty() and not dead:
		var hit := cw.bouncer_query(center, radius * 0.9)
		if hit.is_empty():
			_bouncer_key = ""
		else:
			var key := str(hit.obstacle.get_instance_id()) if hit.obstacle != null else str(hit.rect)
			if key != _bouncer_key:
				_bouncer_key = key
				var imp: Vector2 = hit.impulse
				var il := imp.length()
				if il > 0.001:
					var dir := imp / il
					for i in n:
						var v := _vel[i]
						v -= dir * minf(0.0, v.dot(dir))
						var lead := clampf(-(points[i] - center).normalized().dot(dir), 0.0, 1.0)
						_vel[i] = v + imp * (1.0 + 0.22 * lead)
					_cvel -= dir * minf(0.0, _cvel.dot(dir))
					_cvel += imp
					if _drive_on:
						_knock_v += imp - dir * minf(0.0, (_anchor_v + _knock_v).dot(dir))
					velocity = imp
					impact.emit(il, center - dir * radius, dir)
					_impact_cd = IMPACT_COOLDOWN
					_squash(dir, -0.22)
					if _expr_timer <= 0.0:
						set_expression("excited", 0.5)
	else:
		_bouncer_key = ""

	if _hit_speed > IMPACT_MIN and _impact_cd <= 0.0:
		impact.emit(_hit_speed, _hit_pos, _hit_nrm)
		_impact_cd = IMPACT_COOLDOWN
		_squash(_hit_nrm, clampf((_hit_speed - 150.0) / 2300.0, 0.0, 0.3))
		if _hit_speed > 750.0 and _expr_timer <= 0.0 and not dead:
			set_expression("squint", 0.22)

	# anticipation: a sharp reversal of the drive squashes the body before it shoots the other way
	if _drive_on and _ant_cd <= 0.0:
		var vl := va.length()
		var al := _anchor_v.length()
		if vl > 420.0 and al > 250.0 and _anchor_v.dot(va) < -0.25 * al * vl:
			_squash(va / vl, clampf(vl / 2600.0, 0.0, 1.0) * 0.22 + 0.06)
			_ant_cd = 0.28

	if dead and _death_t >= DEATH_TIME and not _death_emitted:
		_death_emitted = true
		death_finished.emit()


func _reform(c: Vector2, v: Vector2) -> void:
	if not c.is_finite():
		c = target if target.is_finite() else Vector2.ZERO
	if not v.is_finite():
		v = Vector2.ZERO
	_update_rest(0.0)
	for i in point_count:
		points[i] = c + _rest[i]
		_vel[i] = v
	_cpos = c
	_cvel = v
	_rot = 0.0
	center = c
	velocity = v
	_last_good = c
	_anchor = c
	_anchor_v = v
	_knock = Vector2.ZERO
	_knock_v = Vector2.ZERO


func teleport(p: Vector2) -> void:
	_update_rest(0.0)
	for i in point_count:
		points[i] = p + _rest[i]
		_vel[i] = Vector2.ZERO
		_ghost[i] = 0.0
	_cpos = p
	_cvel = Vector2.ZERO
	_rot = 0.0
	center = p
	target = p
	velocity = Vector2.ZERO
	_last_good = p
	_bouncer_key = ""
	_anchor = p
	_anchor_v = Vector2.ZERO
	_knock = Vector2.ZERO
	_knock_v = Vector2.ZERO
	_tshift = Vector2.ZERO
	_dash_t = -1.0


func apply_impulse(v: Vector2) -> void:
	if not v.is_finite():
		return
	for i in point_count:
		_vel[i] += v
	_cvel += v
	velocity += v
	if _drive_on:
		_knock_v += v


## Radial bulge (gulp when absorbing a droplet). strength ~1.
func gulp(strength: float = 1.0) -> void:
	_radial_kick(150.0 * clampf(strength, 0.0, 3.0) * radius / Tuning.BLOB_RADIUS)


func _radial_kick(speed: float) -> void:
	for i in point_count:
		_vel[i] += (points[i] - center).normalized() * speed


## Poke the body at a point (screen coords): nearby points are pushed inward, the rest bulges.
func poke(at: Vector2, strength: float = 1.0) -> void:
	for i in point_count:
		var d := points[i] - at
		var k := clampf(1.0 - d.length() / (radius * 1.6), 0.0, 1.0)
		var out := (points[i] - center).normalized()
		_vel[i] += out * (-420.0 * k + 60.0 * (1.0 - k)) * strength


func get_area() -> float:
	var n := point_count
	var a := 0.0
	var p := points[n - 1]
	for i in n:
		var q := points[i]
		a += p.x * q.y - q.x * p.y
		p = q
	return absf(a) * 0.5


func get_rest_area() -> float:
	return PI * radius * radius


## Current area / current target area (1 = relaxed, < CRUSH_RATIO = crushed).
func compression() -> float:
	return get_area() / _target_area


func get_width() -> float:
	var mn := INF
	var mx := -INF
	for p in points:
		mn = minf(mn, p.x)
		mx = maxf(mx, p.x)
	return mx - mn


func get_height() -> float:
	var mn := INF
	var mx := -INF
	for p in points:
		mn = minf(mn, p.y)
		mx = maxf(mx, p.y)
	return mx - mn


## duration > 0: temporary expression, then back to the base one. duration <= 0: becomes the base expression.
func set_expression(expr: String, duration: float = 0.6) -> void:
	if dead and expr != "dizzy":
		return
	if duration > 0.0:
		_expr_timer = duration
	else:
		_base_expr = expr
		_expr_timer = 0.0
	expression = expr
	if expr == "hurt":
		_flash = 1.0
		_radial_kick(-90.0)
		_shiver = maxf(_shiver, 0.7)
		_react = ""


func play_spawn() -> void:
	dead = false
	_death_t = -1.0
	_death_emitted = false
	_render_alpha = 1.0
	_spawn_t = 0.0
	_dash_t = -1.0
	var c := center
	_update_rest(0.0)
	for i in point_count:
		points[i] = c + _rest[i]
		_vel[i] = Vector2.ZERO
	_cpos = c
	_cvel = Vector2.ZERO
	_anchor = c
	_anchor_v = Vector2.ZERO
	set_expression("happy", 0.8)
	_face.blink_now()


func play_merge_wobble() -> void:
	for i in point_count:
		var d := _dirs[i]
		_vel[i] += Vector2(d.x * 260.0, -d.y * 200.0) * radius / Tuning.BLOB_RADIUS
	_squash(Vector2.RIGHT, -0.15)
	set_expression("happy", 0.7)


func play_death() -> void:
	if dead and _death_t >= 0.0:
		return
	dead = true
	driven = false
	squeeze_input = false
	_death_t = 0.0
	_death_emitted = false
	_flash = 0.6
	expression = "dizzy"
	_expr_timer = 0.0
	_dash_t = -1.0
	_charge = 0.0
	_fever = false
	_danger = 0.0
	_react = ""


# ---------------------------------------------------------------- presentation

func _apply_skin() -> void:
	var d: Dictionary = skin_data
	if d.is_empty():
		d = _fetch_skin(skin_id)
	_base_col = _to_color(d.get("base", Color("ff7eb6")), Color("ff7eb6"))
	_sec_col = _to_color(d.get("secondary", Color("ffd1e6")), Color("ffd1e6"))
	var pat := str(d.get("pattern", "solid"))
	var pat_i := PATTERNS.find(pat)
	_glow = clampf(float(d.get("glow", 0.0)), 0.0, 1.0)
	_mat.set_shader_parameter("base_color", _base_col)
	_mat.set_shader_parameter("secondary_color", _sec_col)
	_mat.set_shader_parameter("pattern", maxi(pat_i, 0))
	_mat.set_shader_parameter("gloss", clampf(float(d.get("gloss", 0.8)), 0.0, 1.0))
	_mat.set_shader_parameter("translucency", clampf(float(d.get("translucency", 0.25)), 0.0, 1.0))
	_mat.set_shader_parameter("time_offset", _time_offset)
	_mat.set_shader_parameter("core_color", _base_col.lerp(Color.WHITE, 0.55))
	# outline: a deep, saturated version of the body colour (dark skins get a lifted rim instead)
	var lum := _base_col.get_luminance()
	if lum < 0.22:
		_outline_col = _base_col.lerp(_sec_col, 0.45).darkened(0.35)
	elif _base_col.s < 0.18:
		var tint := _sec_col if _sec_col.s > 0.18 else Color("9b7fe0")
		_outline_col = Color.from_hsv(tint.h, clampf(tint.s * 0.8 + 0.2, 0.35, 0.7), 0.55)
	else:
		_outline_col = Art.shade(_base_col, -0.42)
	_outline_col.a = 0.95
	_face.eye_style = eye_id
	_face.outline_color = _outline_col
	_face.body_color = _base_col


func _fetch_skin(id: String) -> Dictionary:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var gd := (ml as SceneTree).root.get_node_or_null("GameData")
		if gd != null and gd.has_method("get_item"):
			var it = gd.get_item("skin", id)
			if it is Dictionary:
				return it
	return {}


static func _to_color(v, fallback: Color) -> Color:
	if v is Color:
		return v
	if v is String and Color.html_is_valid(v):
		return Color(v)
	return fallback


func _process(delta: float) -> void:
	_anim_time += delta
	if dead and Time.get_ticks_msec() - _last_step_ms > 60:
		if _idle_cw == null:
			_idle_cw = CollisionWorld.new()
		_idle_cw.bounds = _bounds
		step(minf(delta, 1.0 / 30.0), _idle_cw)
	if _expr_timer > 0.0:
		_expr_timer -= delta
		if _expr_timer <= 0.0:
			_expr_timer = 0.0
			expression = _base_expr
	_flash = maxf(0.0, _flash - delta * 5.0)
	_shield = move_toward(_shield, 1.0 if ((in_safe_zone or _pw_shield) and not dead) else 0.0, delta * 4.0)
	if not is_visible_in_tree():
		return

	var a := 1.0
	if dead and _death_t >= 0.0:
		a = 1.0 if _death_t < DEATH_TIME - 0.05 else 0.0
	_render_alpha = a
	var flick := 1.0
	if blink_invuln and not dead:
		flick = 0.3 if fmod(_anim_time, 0.16) < 0.07 else 1.0
	_mat.set_shader_parameter("flash", _flash * 0.85)
	_mat.set_shader_parameter("shield", _shield)
	_mat.set_shader_parameter("alpha_mul", a)
	_mat.set_shader_parameter("fever", _fever_s)
	var gh := _ghost_s
	if ghost_flicker and gh > 0.0:
		gh *= 0.35 + 0.65 * float(fmod(_anim_time, 0.22) < 0.13)
	_mat.set_shader_parameter("ghost", gh)
	var ch := _charge_s if not dead else 0.0
	_mat.set_shader_parameter("charge", ch)
	_body.modulate.a = flick
	_face.tick(delta, self)
	if a > 0.0:
		_body.queue_redraw()


func get_display_expression() -> String:
	if dead:
		return "dizzy"
	if expression == "idle" and squeeze > 0.45:
		return "squint"
	return expression


# ---------------------------------------------------------------- rendering (one draw call)

## Fixed part of the batch (constant topology, rebuilt only when the point count changes):
## [shadow soft ring][glow soft ring][shield soft ring][jelly body mesh][outline AA band]
func _build_mesh_topology() -> void:
	var n := point_count
	var m := n * subdiv
	_outline.resize(m)
	_onrm.resize(m)
	_cr_w.resize(subdiv * 4)
	for k in subdiv:
		var t := float(k) / float(subdiv)
		var t2 := t * t
		var t3 := t2 * t
		_cr_w[k * 4 + 0] = 0.5 * (-t + 2.0 * t2 - t3)
		_cr_w[k * 4 + 1] = 0.5 * (2.0 - 5.0 * t2 + 3.0 * t3)
		_cr_w[k * 4 + 2] = 0.5 * (t + 4.0 * t2 - 3.0 * t3)
		_cr_w[k * 4 + 3] = 0.5 * (-t2 + t3)
	var b := _batch
	var k := n
	_v_shadow = 0
	_v_glow = 2 * k + 1
	_v_shield = 4 * k + 2
	_v_body = 6 * k + 3
	_v_line = _v_body + 2 * m + 1
	var nv := _v_line + 4 * m
	var ni := 27 * k + 9 * m + 18 * m
	b.pts.resize(BatchScript._po2(nv + 512))
	b.cols.resize(b.pts.size())
	b.uvs.resize(b.pts.size())
	b.idx.resize(BatchScript._po2(ni + 1024))
	b.base_v = nv
	b.base_i = ni
	var wh: Vector2 = b.white
	for i in nv:
		b.uvs[i] = wh
		b.cols[i] = Color.WHITE
		b.pts[i] = Vector2.ZERO
	var w := 0
	for base in [_v_shadow, _v_glow, _v_shield]:
		for i in k:
			var j := (i + 1) % k
			for q in [0, 1 + i, 1 + j, 1 + i, 1 + k + i, 1 + k + j, 1 + i, 1 + k + j, 1 + j]:
				b.idx[w] = base + q
				w += 1
	# jelly body: inner fan + ring (UV = material frame, < 2 => jelly shading)
	for i in m:
		var a := -PI * 0.5 + TAU * float(i) / float(m)
		var uv := Vector2(0.5, 0.5) + Vector2(cos(a), sin(a)) * 0.5
		b.uvs[_v_body + 1 + i] = Vector2(0.5, 0.5) + (uv - Vector2(0.5, 0.5)) * 0.55
		b.uvs[_v_body + 1 + m + i] = uv
	b.uvs[_v_body] = Vector2(0.5, 0.5)
	for i in m:
		var j := (i + 1) % m
		for q in [0, 1 + i, 1 + j, 1 + i, 1 + m + i, 1 + m + j, 1 + i, 1 + m + j, 1 + j]:
			b.idx[w] = _v_body + q
			w += 1
	# outline band: 4 vertices per outline point (outer fringe, outer, inner, inner fringe)
	for i in m:
		var j := (i + 1) % m
		var va := _v_line + i * 4
		var vb := _v_line + j * 4
		for s in 3:
			for q in [va + s, vb + s, vb + s + 1, va + s, vb + s + 1, va + s + 1]:
				b.idx[w] = q
				w += 1
	_outline_drawn = Color(0, 0, 0, 0)
	_glow_live = true
	_shield_live = true


## Smooth outline (local coords, incl. the render offset) + normals. Returns the local centroid.
func _build_outline() -> Vector2:
	var n := point_count
	var xf := transform.affine_inverse()
	var sd := subdiv
	var m := n * sd
	var c := Vector2.ZERO
	var off := _render_off
	var w := _cr_w
	var p0 := points[n - 1]
	var p1 := points[0]
	var p2 := points[1 % n]
	for i in n:
		var p3 := points[(i + 2) % n]
		for k in sd:
			var b := k * 4
			var q := xf * (p0 * w[b] + p1 * w[b + 1] + p2 * w[b + 2] + p3 * w[b + 3]) + off
			_outline[i * sd + k] = q
			c += q
		p0 = p1
		p1 = p2
		p2 = p3
	c /= float(m)
	var prv := _outline[m - 1]
	for i in m:
		var nxt := _outline[i + 1 if i + 1 < m else 0]
		var t := nxt - prv
		var tl := t.length()
		_onrm[i] = Vector2(t.y, -t.x) / tl if tl > 0.0001 else Vector2.UP
		prv = _outline[i]
	return c


## Soft feathered ring from every `subdiv`-th outline point into the fixed slot at v0.
func _soft_ring(v0: int, c: Vector2, off: Vector2, grow: float, feather: float, col: Color, scale: float = 1.0) -> void:
	var b := _batch
	var bp: PackedVector2Array = b.pts
	var bc: PackedColorArray = b.cols
	var k := point_count
	var sd := subdiv
	var clear := Color(col.r, col.g, col.b, 0.0)
	bp[v0] = c + off
	bc[v0] = col
	for i in k:
		var q := _outline[i * sd]
		var d := (q - c) * scale
		var dl := d.length()
		var dn := d / dl if dl > 0.001 else Vector2.UP
		var a := c + d + dn * grow + off
		bp[v0 + 1 + i] = a
		bp[v0 + 1 + k + i] = a + dn * feather
		bc[v0 + 1 + i] = col
		bc[v0 + 1 + k + i] = clear
	b.pts = bp
	b.cols = bc


func _collapse(v0: int, cnt: int, p: Vector2) -> void:
	var b := _batch
	var bp: PackedVector2Array = b.pts
	for i in cnt:
		bp[v0 + i] = p
	b.pts = bp


func _draw_body() -> void:
	if points.size() < 3 or _render_alpha <= 0.0:
		return
	# render-only offsets: visual hop, shiver / charge quiver
	var off := Vector2(0.0, _hop_off)
	var qv := _shiver * 1.6 + _charge_s * 2.2 + maxf(_danger_s - 0.8, 0.0) * 3.0
	if qv > 0.01:
		off += Vector2(sin(_anim_time * 91.0), cos(_anim_time * 77.0)) * qv * radius / Tuning.BLOB_RADIUS
	_render_off = off
	var c := _build_outline()
	var m := _outline.size()
	var mn := _outline[0]
	var mx := _outline[0]
	for q in _outline:
		mn = mn.min(q)
		mx = mx.max(q)
	_face.set_shape(_outline, c, (mx - mn) * 0.5, (mn + mx) * 0.5)
	var b := _batch
	b.begin()
	var r := radius
	var k := point_count
	# shadow stays on the ground during hops (and fades a little)
	if draw_shadow:
		var lift := clampf(-_hop_off / maxf(r, 1.0), 0.0, 1.0)
		_soft_ring(_v_shadow, c - off, Vector2(r * 0.1, r * 0.32), -r * 0.08, r * 0.42,
			Color(0.24, 0.07, 0.25, 0.2 * (1.0 - 0.45 * lift)), 1.0 - 0.2 * lift)
	else:
		_collapse(_v_shadow, 2 * k + 1, c)
	var glow := _glow if Tuning.quality > 0 else 0.0
	var fev := _fever_s if Tuning.quality > 0 else 0.0
	if glow > 0.0 or fev > 0.0:
		var pulse := 0.85 + 0.15 * sin(_anim_time * 3.0)
		var gc := _base_col.lerp(_sec_col, 0.4).lightened(0.25)
		gc.a = 0.55 * glow * pulse
		gc = gc.lerp(Color(1.0, 0.82, 0.3, 0.5 * pulse), fev)
		var g := maxf(glow, fev * 0.8)
		_soft_ring(_v_glow, c, Vector2.ZERO, r * 0.02, r * (0.35 + 0.45 * g) * pulse, gc)
		_glow_live = true
	elif _glow_live:
		_collapse(_v_glow, 2 * k + 1, c)
		_glow_live = false
	if _shield > 0.0:
		var sp := 0.9 + 0.1 * sin(_anim_time * 5.0)
		var shc := Color(0.55, 0.82, 1.0, 0.55 * _shield) if _pw_shield else Color(0.6, 1.0, 0.92, 0.45 * _shield)
		_soft_ring(_v_shield, c, Vector2.ZERO, r * 0.1, r * 0.75 * sp, shc)
		_shield_live = true
	elif _shield_live:
		_collapse(_v_shield, 2 * k + 1, c)
		_shield_live = false
	# jelly mesh
	var bp: PackedVector2Array = b.pts
	var vb := _v_body
	bp[vb] = c
	for i in m:
		var q := _outline[i]
		bp[vb + 1 + i] = c + (q - c) * 0.55
		bp[vb + 1 + m + i] = q
	# outline band (anti-aliased both sides)
	var f := maxf(r / Tuning.BLOB_RADIUS, 0.15)
	var hw := clampf(1.6 + 1.4 * f, 1.6, 4.4) * 0.5
	var core := maxf(hw - 0.5, 0.3)
	var outer := hw + 0.5
	var vl := _v_line
	for i in m:
		var q := _outline[i]
		var nn := _onrm[i]
		var v := vl + i * 4
		bp[v] = q + nn * outer
		bp[v + 1] = q + nn * core
		bp[v + 2] = q - nn * core
		bp[v + 3] = q - nn * outer
	b.pts = bp
	var oc := _outline_col.lerp(Color(0.72, 0.42, 0.05, 0.95), _fever_s * 0.8)
	if oc != _outline_drawn:
		_outline_drawn = oc
		var bc: PackedColorArray = b.cols
		var clear := Color(oc.r, oc.g, oc.b, 0.0)
		for i in m:
			var v := vl + i * 4
			bc[v] = clear
			bc[v + 1] = oc
			bc[v + 2] = oc
			bc[v + 3] = clear
		b.cols = bc
	# dynamic: face, extras, shield ring
	_face.build(b, self)
	b.flush(_body.get_canvas_item())
